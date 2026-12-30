import SwiftUI
import WordCore

/// The buttons above the text.
struct WordToolbar: ToolbarContent {
    @Environment(\.horizontalSizeClass) private var width
    let model: WordModel
    @Binding var display: WordScreen.Display
    let close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", action: close)
        }
        if model.phase == .ready {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Undo", systemImage: "arrow.uturn.backward") { run(.undo) }
                    .disabled(!model.selection.canUndo)
                    .accessibilityIdentifier("word.undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { run(.redo) }
                    .disabled(!model.selection.canRedo)
                    .accessibilityIdentifier("word.redo")
                if width == .regular {
                    Button("Search", systemImage: "magnifyingglass") { display.isSearching.toggle() }
                    if model.story == .body {
                        Button("Comments", systemImage: "text.bubble") { display.showsComments.toggle() }
                    }
                }
                Menu("More", systemImage: "ellipsis.circle") { WordMenu(model: model, display: $display) }
            }
        }
    }

    private func run(_ command: WordCommand) {
        Task { await model.run(command) }
    }
}

/// Everything that is not needed all the time.
private struct WordMenu: View {
    let model: WordModel
    @Binding var display: WordScreen.Display

    var body: some View {
        Section {
            Button("Find and replace", systemImage: "magnifyingglass") { display.isSearching = true }
                .keyboardShortcut("f")
            if model.story == .body {
                Button("Comments", systemImage: "text.bubble") { display.showsComments = true }
                Button("Contents", systemImage: "list.bullet.indent") { display.sheet = .contents }
            }
            Button("Count the words", systemImage: "number") { display.sheet = .count }
        }
        Section {
            Toggle("Show the paper", systemImage: "doc.plaintext", isOn: isPaper)
            Menu("Headers and footers", systemImage: "rectangle.topthird.inset.filled") {
                ForEach(model.word?.margins ?? []) { margin in
                    Button {
                        Task { await model.show(.margin(margin.id)) }
                    } label: {
                        Text(model.word?.title(of: margin) ?? "")
                        if !margin.text.isEmpty { Text(margin.text) }
                    }
                }
            }
        }
        Section {
            Button("Save", systemImage: "square.and.arrow.down") { attempt { try await model.file.save() } }
                .keyboardShortcut("s")
                .disabled(!model.file.hasUnsavedChanges)
            Button("Save as a copy", systemImage: "doc.on.doc") { attempt { try await model.file.saveCopy() } }
            Menu("Export", systemImage: "arrow.up.doc") {
                Button("PDF", systemImage: "doc.richtext") { export(.pdf) }
                Button("Plain text", systemImage: "doc.plaintext") { export(.txt) }
            }
            Button("Share", systemImage: "square.and.arrow.up") {
                attempt { display.sheet = .share(try await model.file.share()) }
            }
        }
    }

    private func export(_ kind: WordExportKind) { Task { await model.export(as: kind, with: WordPrinter()) } }

    private var isPaper: Binding<Bool> {
        Binding { model.preferences.isPaper } set: { isPaper in Task { await model.setPaper(isPaper) } }
    }

    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        Task { await model.file.attempt(work) }
    }
}
