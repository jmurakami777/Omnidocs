import PhotosUI
import SwiftUI
import WordCore

/// Everything that opens over the text.
enum WordSheet: Identifiable {
    case contents, count, table
    /// - Parameter asksForText: when nothing is selected that could become the link.
    case link(address: String, asksForText: Bool)
    /// What a picture shows, for people who cannot see it.
    case description(String)
    /// Nil: a new one.
    case comment(WordComment?)
    /// The file exists only as long as the copy is held here.
    case share(TemporaryCopy)

    var id: String {
        switch self {
        case .contents: "contents"
        case .count: "count"
        case .table: "table"
        case .link: "link"
        case .description: "description"
        case .comment(let comment): "comment \(comment?.id ?? 0)"
        case .share: "share"
        }
    }
}

extension View {
    func wordSheets(_ model: WordModel, _ display: Binding<WordScreen.Display>) -> some View {
        modifier(WordSheets(model: model, display: display))
    }
}

private struct WordSheets: ViewModifier {
    @State private var photo: PhotosPickerItem?
    let model: WordModel
    @Binding var display: WordScreen.Display

    func body(content: Content) -> some View {
        content
            .sheet(item: $display.sheet) { sheet in view(for: sheet) }
            .photosPicker(isPresented: isChoosing(from: .photos), selection: $photo, matching: .images)
            .fileImporter(isPresented: isChoosing(from: .files), allowedContentTypes: [.image]) { result in
                insert { try PictureFile(try result.get()) }
            }
            .onChange(of: photo) { _, photo in
                guard let photo else { return }
                self.photo = nil
                insert { try PictureFile(try await photo.loadTransferable(type: Data.self) ?? Data()) }
            }
    }

    private func isChoosing(from source: WordScreen.PictureSource) -> Binding<Bool> {
        Binding { display.pictureSource == source } set: { if !$0 { display.pictureSource = nil } }
    }

    private func insert(_ picture: @escaping @Sendable () async throws -> PictureFile) {
        Task {
            await model.file.attempt {
                let picture = try await model.file.jobs.run("Preparing the picture") { _ in try await picture() }
                await model.insert(picture)
            }
        }
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }

    private func save(_ comment: WordComment?, text: String) {
        if let comment { return model.change(comment, to: text) }
        Task { await model.addComment(text) }
    }

    @ViewBuilder private func view(for sheet: WordSheet) -> some View {
        switch sheet {
        case .contents: WordContentsView(model: model)
        case .count: WordCountView(model: model)
        case .table: WordTableView { rows, columns in run(.table(rows: rows, columns: columns)) }
        case .link(let address, let asksForText):
            WordLinkView(address: address, asksForText: asksForText) { address, text in
                run(.link(address, text: text))
            }
        case .description(let text): WordDescriptionView(text: text) { run(.pictureLabel($0)) }
        case .comment(let comment):
            WordCommentEntry(author: Bindable(model.preferences).author, comment: comment) { save(comment, text: $0) }
        case .share(let copy): ShareSheet(files: copy.items).presentationDetents([.medium, .large])
        }
    }
}

// MARK: Contents

/// All headings. A touch goes there.
private struct WordContentsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var headings: [WordHeading]?
    let model: WordModel

    var body: some View {
        NavigationStack {
            Group {
                if let headings, headings.isEmpty {
                    ContentUnavailableView(
                        "No headings", systemImage: "list.bullet.indent",
                        description: Text("Paragraphs with a style such as \"Heading 1\" appear here.")
                    )
                } else {
                    List(headings ?? []) { heading in line(heading) }.listStyle(.plain)
                }
            }
            .navigationTitle("Contents")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { headings = await model.ask { try await $0.headings() } ?? [] }
    }

    private func line(_ heading: WordHeading) -> some View {
        Button {
            Task { await model.ask { try await $0.go(to: heading) } }
            dismiss()
        } label: {
            Text(heading.text)
                .fontWeight(heading.level == 1 ? .semibold : .regular)
                .padding(.leading, CGFloat(heading.level - 1) * 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Goes to this heading")
    }
}

// MARK: Count

private struct WordCountView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var count: WordCount?
    let model: WordModel

    var body: some View {
        NavigationStack {
            List {
                if let selected = count?.selected { numbers("Selected text", selected) }
                if let all = count?.all { numbers(model.margin ?? "Whole text", all) }
            }
            .navigationTitle("Count")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
        .task { count = await model.ask { try await $0.count() } }
    }

    private func numbers(_ title: String, _ numbers: WordCount.Numbers) -> some View {
        Section(title) {
            LabeledContent("Words", value: numbers.words.formatted())
            LabeledContent("Characters without spaces", value: numbers.characters.formatted())
            LabeledContent("Characters with spaces", value: numbers.withSpaces.formatted())
            LabeledContent("Paragraphs", value: numbers.paragraphs.formatted())
        }
        .monospacedDigit()
    }
}

// MARK: Table

private struct WordTableView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rows = 3
    @State private var columns = 3
    let insert: (Int, Int) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Stepper("Rows: \(rows)", value: $rows, in: 1...100)
                Stepper("Columns: \(columns)", value: $columns, in: 1...20)
            }
            .monospacedDigit()
            .navigationTitle("New table")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Insert") {
                        insert(rows, columns)
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: Link

private struct WordLinkView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var address: String
    @State private var text = ""
    let asksForText: Bool
    let save: (String, String) -> Void

    init(address: String, asksForText: Bool, save: @escaping (String, String) -> Void) {
        _address = State(initialValue: address)
        self.asksForText = asksForText
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address", text: $address)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("address")
                    if asksForText {
                        TextField("Text", text: $text).accessibilityIdentifier("link text")
                    }
                } footer: {
                    Text("A web page or a mail address.")
                }
            }
            .navigationTitle("Link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        if let link = WordAddress(typed: address) { save(link.text, text.isEmpty ? address : text) }
                        dismiss()
                    }
                    .disabled(WordAddress(typed: address) == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

// MARK: Words of a picture and of a comment

private struct WordDescriptionView: View {
    @State var text: String
    let save: (String) -> Void

    var body: some View {
        WordEntry(title: "Description", footer: "For people who cannot see the picture.", text: $text) { save(text) }
    }
}

private struct WordCommentEntry: View {
    @State private var text: String
    @Binding var author: String
    let isNew: Bool
    let save: (String) -> Void

    init(author: Binding<String>, comment: WordComment?, save: @escaping (String) -> Void) {
        _author = author
        _text = State(initialValue: comment?.text ?? "")
        isNew = comment == nil
        self.save = save
    }

    var body: some View {
        WordEntry(
            title: isNew ? "New comment" : "Change the comment", footer: nil, isRequired: true, text: $text
        ) {
            save(text)
        } more: {
            if isNew {
                Section {
                    TextField("Your name", text: $author).textContentType(.name).accessibilityIdentifier("author")
                } footer: {
                    Text("Everybody who gets the file can read this name. You can leave it empty.")
                }
            }
        }
    }
}

/// A sheet for some words.
private struct WordEntry<More: View>: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    let title: String
    let footer: String?
    var isRequired = false
    @Binding var text: String
    let save: () -> Void
    @ViewBuilder let more: () -> More

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(title, text: $text, axis: .vertical)
                        .lineLimit(3...12)
                        .focused($isFocused)
                        .accessibilityIdentifier("words")
                } footer: {
                    if let footer { Text(footer) }
                }
                more()
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .disabled(isRequired && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }
}

extension WordEntry where More == EmptyView {
    init(title: String, footer: String?, text: Binding<String>, save: @escaping () -> Void) {
        self.init(title: title, footer: footer, text: text, save: save) { EmptyView() }
    }
}
