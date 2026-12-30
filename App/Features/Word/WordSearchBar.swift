import SwiftUI

/// Looks for words in the text, and puts others in their place.
struct WordSearchBar: View {
    @FocusState private var isFocused: Bool
    @State private var isReplacing = false
    @Bindable var model: WordModel
    let close: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Theme.quiet).accessibilityHidden(true)
                    field("Find", text: $model.search.query)
                        .focused($isFocused)
                        .submitLabel(.search)
                        .onSubmit { move(1) }
                        .accessibilityIdentifier("search")
                    Text(status).font(.footnote).monospacedDigit().foregroundStyle(Theme.quiet)
                        .accessibilityIdentifier("search-status")
                }
                .modifier(WordFieldLook())
                Group {
                    Button("Previous place", systemImage: "chevron.up") { move(-1) }
                    Button("Next place", systemImage: "chevron.down") { move(1) }
                }
                .disabled(model.search.found.count == 0)
                options
                Button("Close the search", systemImage: "xmark.circle.fill") {
                    Task { await model.endSearch() }
                    close()
                }
            }
            if isReplacing { replacement }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(PDFBarButtonStyle())
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
        .onAppear { isFocused = true }
        .task(id: Wanted(query: model.search.query, options: model.search.options)) {
            // Someone who is still typing does not want results for half a word.
            guard (try? await Task.sleep(for: .milliseconds(250))) != nil else { return }
            await model.find()
        }
    }

    private struct Wanted: Equatable {
        let query: String
        let options: WordFindOptions
    }

    private var options: some View {
        Menu("Options", systemImage: "slider.horizontal.3") {
            Toggle("Replace", isOn: $isReplacing)
            Toggle("Same capital letters", isOn: $model.search.options.matchesCase)
            Toggle("Whole words", isOn: $model.search.options.wholeWords)
        }
    }

    private var replacement: some View {
        HStack(spacing: 4) {
            field("Replace with", text: $model.search.replacement)
                .accessibilityIdentifier("replacement")
                .modifier(WordFieldLook())
            Group {
                Button("Replace") { Task { await model.replaceFound() } }
                Button("All") { Task { await replaceAll() } }.accessibilityLabel("Replace all")
            }
            .labelStyle(.titleOnly)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 4)
            .disabled(model.search.found.count == 0)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text).autocorrectionDisabled().textInputAutocapitalization(.never)
    }

    private var status: String {
        let found = model.search.found
        if let current = found.current, found.count > 0 { return "\(current + 1) of \(found.count)" }
        return model.search.hasFoundNothing ? "Not found" : ""
    }

    private func move(_ direction: Int) {
        Task { await model.moveFound(by: direction) }
    }

    private func replaceAll() async {
        let count = await model.replaceAllFound()
        model.file.notice = count == 1 ? "One place was changed." : "\(count) places were changed."
    }
}

private struct WordFieldLook: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Theme.paper, in: .capsule)
            .overlay { Capsule().stroke(Theme.paperEdge, lineWidth: 1) }
    }
}
