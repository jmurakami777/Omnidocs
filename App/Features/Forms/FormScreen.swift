import FormsCore
import SheetCore
import SwiftUI

/// A form over the whole window: its questions, the page to fill it in, and the answers.
struct FormScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var shared: TemporaryCopy?
    @Bindable var model: FormModel

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.desk)
                .navigationTitle(model.file.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .toolbarBackground(.visible, for: .navigationBar)
        }
        .sheet(item: $shared) { ShareSheet(files: $0.items).presentationDetents([.medium, .large]) }
        .documentQuestions(model.file.questions)
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.file.problem ?? "")
        }
        .task { await model.open() }
        .savesByItself(model.file)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .opening: ProgressView("Opening")
        case .failed(let message):
            ContentUnavailableView(
                "This form cannot be shown", systemImage: "exclamationmark.triangle", description: Text(message)
            )
        case .ready:
            Group {
                switch model.page {
                case .questions: FormQuestionsView(model: model)
                case .fill: FormFillView(model: model)
                case .answers: FormAnswersView(model: model)
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) { pages }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                DocumentMessages(notice: Bindable(model.file).notice, jobs: model.file.jobs)
            }
        }
    }

    private var pages: some View {
        Picker("Page", selection: $model.page) {
            Text("Questions").tag(FormModel.Page.questions)
            Text("Fill in").tag(FormModel.Page.fill)
            Text("Answers").tag(FormModel.Page.answers)
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 480)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark") { Task { if await model.file.close() { dismiss() } } }
        }
        if model.phase == .ready {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis.circle") { menu }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Section("Export the answers") {
            Button("Excel", systemImage: "tablecells") { export(.excel) }
            Menu("CSV", systemImage: "text.justify.left") {
                Button("With commas") { export(.csv(.comma)) }
                Button("With semicolons") { export(.csv(.semicolon)) }
                Button("With tabs") { export(.csv(.tab)) }
            }
        }
        .disabled(model.responses.isEmpty)
        Section {
            Button("Save", systemImage: "square.and.arrow.down") {
                Task { await model.file.attempt { try await model.file.save() } }
            }
            .keyboardShortcut("s")
            .disabled(!model.file.hasUnsavedChanges)
            Button("Save as a copy", systemImage: "doc.on.doc") {
                Task { await model.file.attempt { try await model.file.saveCopy() } }
            }
            Button("Share the form with its answers", systemImage: "square.and.arrow.up") {
                Task { shared = await model.file.attempt { try await model.file.share() } }
            }
        }
    }

    private func export(_ kind: FormExportKind) { Task { await model.export(as: kind) } }

    private var showsProblem: Binding<Bool> {
        Binding { model.file.problem != nil } set: { if !$0 { model.file.problem = nil } }
    }
}

/// Every copy is something of its own.
extension TemporaryCopy: Identifiable {}

extension FormQuestion.Kind {
    var title: String {
        switch self {
        case .text: "Text"
        case .choice: "Choice"
        case .rating: "Rating"
        case .signature: "Signature"
        case .file: "File"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.cursor"
        case .choice: "checklist"
        case .rating: "star"
        case .signature: "signature"
        case .file: "paperclip"
        }
    }
}
