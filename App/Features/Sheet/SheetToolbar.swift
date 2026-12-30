import SheetCore
import SwiftUI

/// The buttons above the cells.
struct SheetToolbar: ToolbarContent {
    @Environment(\.horizontalSizeClass) private var width
    let model: SheetModel
    @Binding var display: SheetScreen.Display
    let close: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Close", systemImage: "xmark", action: close)
        }
        if model.phase == .ready {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Undo", systemImage: "arrow.uturn.backward") { Task { await model.undo() } }
                    .disabled(model.state?.undoTitle == nil)
                    .accessibilityIdentifier("sheet.undo")
                Button("Redo", systemImage: "arrow.uturn.forward") { Task { await model.redo() } }
                    .disabled(model.state?.redoTitle == nil)
                    .accessibilityIdentifier("sheet.redo")
                if width == .regular {
                    Button("Search", systemImage: "magnifyingglass") { display.isSearching.toggle() }
                }
                Menu("More", systemImage: "ellipsis.circle") { SheetMenu(model: model, display: $display) }
            }
        }
    }
}

/// Everything that is not needed all the time.
private struct SheetMenu: View {
    let model: SheetModel
    @Binding var display: SheetScreen.Display

    var body: some View {
        Section {
            Button("Find and replace", systemImage: "magnifyingglass") { display.isSearching = true }
                .keyboardShortcut("f")
            Button("Go to a cell", systemImage: "arrow.right.to.line") { display.name = .place }
                .keyboardShortcut("g")
        }
        Section {
            Toggle("Keep rows and columns", systemImage: "pin", isOn: toggle(model.isFrozen, model.toggleFreeze))
            Menu("Size", systemImage: "plus.magnifyingglass") {
                ForEach([0.6, 0.8, 1, 1.2, 1.5, 2, 3], id: \.self) { zoom in
                    WordChoiceButton(zoom.formatted(.percent), isChosen: model.zoom == zoom) { model.zoom = zoom }
                }
            }
        }
        Section {
            Button("Save", systemImage: "square.and.arrow.down") { attempt { try await model.file.save() } }
                .keyboardShortcut("s")
                .disabled(!model.file.hasUnsavedChanges && model.edit == nil)
            Button("Save as a copy", systemImage: "doc.on.doc") { attempt { try await model.file.saveCopy() } }
            Menu("Export", systemImage: "arrow.up.doc") {
                export("PDF", .pdf)
                if model.form != nil { export("Excel file", .xlsx) }
                export("CSV with commas", .csv(.comma))
                export("CSV with semicolons", .csv(.semicolon))
                export("Text with tabs", .csv(.tab))
            }
            Button("Share", systemImage: "square.and.arrow.up") {
                attempt { display.dialog = .share(try await model.file.share()) }
            }
        }
    }

    private func export(_ title: String, _ kind: SheetExportKind) -> some View {
        Button(title) { Task { await model.export(as: kind, with: SheetPrinter.writePDF) } }
    }

    private func toggle(_ isOn: Bool, _ change: @escaping @MainActor () async -> Void) -> Binding<Bool> {
        Binding { isOn } set: { _ in Task { await change() } }
    }

    /// What is still in the line above the cells belongs to the file too.
    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        Task { if await model.commit() { await model.file.attempt(work) } }
    }
}
