import PDFCore
import SwiftUI

/// Everything that opens over the pages.
enum PDFSheet: Identifiable {
    /// The words of a note, while no tool is in use.
    case note(PDFMark)
    case signatures
    /// The file exists only as long as the copy is held here.
    case share(TemporaryCopy)

    var id: String {
        switch self {
        case .note(let mark): "note \(mark.id)"
        case .signatures: "signatures"
        case .share: "share"
        }
    }
}

extension View {
    func pdfSheets(_ model: PDFModel, _ display: Binding<PDFScreen.Display>) -> some View {
        modifier(PDFSheets(model: model, display: display))
    }
}

private struct PDFSheets: ViewModifier {
    let model: PDFModel
    @Binding var display: PDFScreen.Display
    /// What the user has decided in a sheet. It starts when the sheet has left the screen, because the work may
    /// have to ask something itself.
    @State private var work: (@MainActor () async throws -> Void)?

    func body(content: Content) -> some View {
        content
            .sheet(item: $display.sheet, onDismiss: startWork) { sheet in view(for: sheet) }
            .sheet(item: question) { question in
                if let editor = model.stage?.editor {
                    PDFTextEntry(title: question.title, text: editor.suggestion(for: question)) {
                        editor.answer(question, with: $0)
                    }
                }
            }
    }

    private var question: Binding<PDFEditor.Question?> {
        Binding { model.stage?.editor?.question } set: { model.stage?.editor?.question = $0 }
    }

    private func startWork() {
        guard let work else { return }
        self.work = nil
        Task { await model.attempt(work) }
    }

    @ViewBuilder private func view(for sheet: PDFSheet) -> some View {
        switch sheet {
        case .note(let mark):
            PDFNoteView(text: mark.text ?? "") {
                work = {
                    let editor = try await model.prepare(for: .marking)
                    editor.select(mark)
                    editor.question = .change(mark)
                }
            }
        case .signatures:
            PDFSignatureSheet(signatures: model.context.signatures) { model.stage?.editor?.signature = $0 }
        case .share(let copy): ShareSheet(files: copy.items).presentationDetents([.medium, .large])
        }
    }
}

/// Reads a note.
private struct PDFNoteView: View {
    @Environment(\.dismiss) private var dismiss
    let text: String
    let change: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text.isEmpty ? "This note is empty." : text)
                    .foregroundStyle(text.isEmpty ? Theme.quiet : Color.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Change") {
                        change()
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// For the words of a text, a note or a stamp.
private struct PDFTextEntry: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isFocused: Bool
    let title: String
    @State var text: String
    let save: (String) -> Void

    var body: some View {
        NavigationStack {
            TextEditor(text: $text)
                .focused($isFocused)
                .padding(.horizontal, 12)
                .accessibilityLabel(title)
                .accessibilityIdentifier("words")
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            save(text)
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }
}
