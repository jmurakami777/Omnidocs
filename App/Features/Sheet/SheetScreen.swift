import FormulaCore
import SheetCore
import SwiftUI

/// An Excel or CSV file over the whole window: the cells, and everything that can be done with them.
struct SheetScreen: View {
    /// What is open around the cells.
    struct Display {
        var isSearching = false
        var dialog: SheetDialog?
        var name: SheetNameQuestion?
        /// The colours above the lower bar.
        var palette: WordPalette?
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var display = Display()
    @State private var keyboard: SheetKeyboard
    let model: SheetModel

    init(model: SheetModel) {
        self.model = model
        _keyboard = State(initialValue: SheetKeyboard(model: model))
    }

    var body: some View {
        NavigationStack {
            sheet
                .background(Theme.desk)
                .navigationTitle(model.file.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { SheetToolbar(model: model, display: $display, close: close) }
                .toolbarBackground(.visible, for: .navigationBar)
        }
        .sheetDialogs(model, $display)
        .documentQuestions(model.file.questions)
        .alert("This did not work", isPresented: showsProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.file.problem ?? "")
        }
        .task { if model.phase == .opening { await model.open() } }
        .task(id: Summed(range: model.selection.range, version: model.state?.version ?? 0, sheet: model.sheetID)) {
            await model.summarize()
        }
        .onChange(of: scenePhase) { old, phase in
            if phase == .inactive { Task { await model.commitQuietly() } }
            // The formulas for today and now can have other values.
            if phase == .active, old != .active { Task { await model.calculateAgain() } }
        }
        .savesByItself(model.file)
    }

    private struct Summed: Equatable {
        let range: CellRange
        let version, sheet: Int
    }

    private var sheet: some View {
        ZStack {
            switch model.phase {
            case .ready: cells
            case .opening: ProgressView("Opening")
            case .failed(let message): failure(message)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            DocumentMessages(notice: Bindable(model.file).notice, jobs: model.file.jobs)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.phase == .ready {
                VStack(spacing: 0) {
                    if display.isSearching { SheetSearchBar(model: model) { display.isSearching = false } }
                    SheetFormulaBar(model: model, keyboard: keyboard) { display.name = .place }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if model.phase == .ready { SheetLowerBar(model: model, keyboard: keyboard, display: $display) }
        }
    }

    @ViewBuilder private var cells: some View {
        if let shown = model.shown, shown.sheet.kind == .cells {
            SheetGridView(
                model: model, keyboard: keyboard,
                content: SheetGrid.Content(
                    shown: shown, selection: model.selection, edit: model.edit, object: model.object, zoom: model.zoom,
                    copied: model.clip.flatMap { $0.sheet == shown.sheet.id ? $0.range : nil }
                )
            ) { display.dialog = $0 }
        } else {
            ContentUnavailableView(
                "This sheet is a chart", systemImage: "chart.bar.xaxis",
                description: Text("OmniDocs keeps it in the file, but cannot show it.")
            )
        }
    }

    private func failure(_ message: String) -> some View {
        ContentUnavailableView {
            Label("This file cannot be shown", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Try again") { Task { await model.open() } }.buttonStyle(.borderedProminent)
        }
    }

    /// Only when all changes are safe, or when the user does not want them.
    private func close() {
        Task { if await model.close() { dismiss() } }
    }

    private var showsProblem: Binding<Bool> {
        Binding { model.file.problem != nil } set: { if !$0 { model.file.problem = nil } }
    }
}

/// The grid of UIKit.
private struct SheetGridView: UIViewRepresentable {
    let model: SheetModel
    let keyboard: SheetKeyboard
    let content: SheetGrid.Content
    let present: (SheetDialog) -> Void

    func makeUIView(context: Context) -> SheetGrid {
        SheetGrid(model: model, keyboard: keyboard, present: present)
    }

    func updateUIView(_ grid: SheetGrid, context: Context) { grid.show(content) }

    /// As large as there is room.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SheetGrid, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 320))
    }
}
