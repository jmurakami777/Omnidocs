import PDFCore
import SwiftUI

/// The buttons above and below the pages.
struct PDFToolbar: ToolbarContent {
    let model: PDFModel
    @Bindable var preferences: PDFPreferences
    @Binding var display: PDFScreen.Display
    let close: () -> Void

    var body: some ToolbarContent {
        if let editor = model.stage?.editor, let tool = editor.tool {
            ToolbarItem(placement: .cancellationAction) {
                Button("Done") {
                    if tool != .blackOut { display.tool = tool }
                    editor.tool = nil
                }
            }
            ToolbarItemGroup(placement: .primaryAction) { PDFUndoButtons(model: model) }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark", action: close).disabled(model.isBusy)
            }
            if model.phase == .ready { readingButtons }
        }
    }

    @ToolbarContentBuilder private var readingButtons: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            Button("Search", systemImage: "magnifyingglass") { display.isSearching.toggle() }
                .keyboardShortcut("f")
            Menu("More", systemImage: "ellipsis.circle") { menu }
        }
        ToolbarItemGroup(placement: .bottomBar) {
            Button("Pages and contents", systemImage: "sidebar.squares.right") {
                if display.panel == .results { display.panel = .pages }
                display.showsPanel.toggle()
            }
            Spacer()
            Button("\(model.info.title(of: model.page)) of \(model.info.pageCount)") { display.isAskingForPage = true }
                .monospacedDigit()
                .accessibilityLabel("Page \(model.info.title(of: model.page)) of \(model.info.pageCount)")
                .accessibilityHint("Goes to another page")
                .accessibilityIdentifier("page")
            Spacer()
            Button(
                model.hasBookmark ? "Remove the bookmark" : "Add a bookmark",
                systemImage: model.hasBookmark ? "bookmark.fill" : "bookmark"
            ) {
                Task { await model.toggleBookmark() }
            }
            Spacer()
            Button("Mark up", systemImage: "pencil.tip.crop.circle") { work(.marking) { $0.tool = display.tool } }
                .disabled(model.isBusy)
        }
    }

    // MARK: Menu

    @ViewBuilder private var menu: some View {
        if model.canUndo || model.canRedo { ControlGroup { PDFUndoButtons(model: model) } }
        Menu("View", systemImage: "eye") {
            Picker("Pages", selection: $preferences.layout) {
                ForEach(PDFPreferences.Layout.allCases) { Text($0.title).tag($0) }
            }
            Picker("Paper", selection: $preferences.paper) {
                ForEach(PDFPreferences.Paper.allCases) { Text($0.title).tag($0) }
            }
        }
        Section {
            Button("Save", systemImage: "square.and.arrow.down") { attempt { try await model.save() } }
                .keyboardShortcut("s")
                .disabled(!model.hasUnsavedChanges)
            Button("Save as a copy", systemImage: "doc.on.doc") { attempt { try await model.saveCopy() } }
            Button("Share or print", systemImage: "square.and.arrow.up") {
                attempt { display.sheet = .share(try await model.share()) }
            }
        }
        .disabled(model.isBusy)
    }

    private func attempt(_ work: @escaping @MainActor () async throws -> Void) {
        Task { await model.attempt(work) }
    }

    /// Starts as soon as nothing stands in the way, such as a missing password for changes.
    private func work(_ purpose: PDFPurpose, _ start: @escaping @MainActor (PDFEditor) -> Void) {
        attempt { start(try await model.prepare(for: purpose)) }
    }
}

struct PDFUndoButtons: View {
    let model: PDFModel

    var body: some View {
        Button("Undo", systemImage: "arrow.uturn.backward") { model.undo() }
            .keyboardShortcut("z")
            .disabled(!model.canUndo)
        Button("Redo", systemImage: "arrow.uturn.forward") { model.redo() }
            .keyboardShortcut("z", modifiers: [.command, .shift])
            .disabled(!model.canRedo)
    }
}
