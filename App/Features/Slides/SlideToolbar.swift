import SlideCore
import SwiftUI

/// The buttons above the slide.
struct SlideToolbar: ToolbarContent {
    let model: SlideModel
    @Binding var display: SlideScreen.Display
    let close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", action: close)
        }
        if model.phase == .ready {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Undo", systemImage: "arrow.uturn.backward") { Task { await model.undo() } }
                    .disabled(model.state?.undoTitle == nil && model.typing == nil)
                    .accessibilityIdentifier("slides.undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { Task { await model.redo() } }
                    .disabled(model.state?.redoTitle == nil)
                    .accessibilityIdentifier("slides.redo")
                Button("Show", systemImage: "play.fill") { present(from: model.slide) }
                    .keyboardShortcut(.return, modifiers: .command)
                    .accessibilityIdentifier("slides.show")
                Menu("More", systemImage: "ellipsis.circle") { menu }
            }
        }
    }

    @ViewBuilder private var menu: some View {
        Section {
            Button("Show from the beginning", systemImage: "play") {
                if let first = model.slides.first { present(from: first.id) }
            }
            Button("Show with notes", systemImage: "text.below.photo") { present(from: model.slide, withNotes: true) }
            Toggle("Notes for the speaker", systemImage: "note.text", isOn: $display.showsNotes)
        }
        Section {
            Button("Theme", systemImage: "paintpalette") { display.dialog = .design }
            Button("Background", systemImage: "rectangle.fill") { display.dialog = .background }
        }
        Section {
            Button("Save", systemImage: "square.and.arrow.down") { attempt { try await model.file.save() } }
                .keyboardShortcut("s")
                .disabled(!model.file.hasUnsavedChanges && model.typing == nil && model.notesDraft == nil)
            Button("Save as a copy", systemImage: "doc.on.doc") { attempt { try await model.file.saveCopy() } }
            Button("Export as PDF", systemImage: "arrow.up.doc") { Task { await model.exportPDF() } }
            Button("Share", systemImage: "square.and.arrow.up") {
                attempt { display.dialog = .share(try await model.file.share()) }
            }
        }
    }

    private func present(from slide: Int, withNotes: Bool = false) {
        Task {
            await model.catchUp()
            await model.endTyping()
            guard let deck = model.deck else { return }
            display.show = PresenterModel(deck, slide: slide, copy: model.copy, showsNotes: withNotes)
        }
    }

    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        Task {
            await model.endTyping()
            await model.file.attempt(work)
        }
    }
}
