import PDFCore
import PDFEngine
import SwiftUI

/// The pages of an open file, with the bars and the column around them.
struct PDFReader: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.followLink) private var followLink
    @Environment(\.horizontalSizeClass) private var width
    @State private var shown: PDFPages.Shown?
    @State private var pageName = ""
    let model: PDFModel
    let preferences: PDFPreferences
    @Binding var display: PDFScreen.Display

    var body: some View {
        pages
            .overlay(alignment: .bottom) { PDFMessages(model: model) }
            .safeAreaInset(edge: .top, spacing: 0) {
                if display.isSearching {
                    PDFSearchBar(search: model.search, showsList: showsResults) { display.isSearching = false }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let editor = model.stage?.editor, let tool = editor.tool {
                    if tool == .blackOut {
                        PDFBlackOutBar(editor: editor) { display.sheet = .blackOut }
                    } else {
                        PDFMarkupBar(editor: editor) { display.sheet = .signatures(nil) }
                    }
                }
            }
            // The size of the page stays while somebody types.
            .ignoresSafeArea(.keyboard, edges: .bottom)
            // Opens the document of every new version.
            .task(id: model.stage?.id) { await show() }
            .task(id: model.search.text) { await model.find() }
            .task(id: model.page) {
                // Someone who only passes by does not stay for a second.
                guard (try? await Task.sleep(for: .seconds(1))) != nil else { return }
                try? await model.remember()
            }
            .inspector(isPresented: $display.showsPanel) {
                PDFPanel(model: model, display: $display, isSheet: width == .compact)
                    .inspectorColumnWidth(min: 240, ideal: 300, max: 400)
                    .presentationDetents([.medium, .large])
            }
            .onChange(of: display.showsPanel) { _, isShown in
                if !isShown { Keyboard.hide() }
            }
            .alert("Go to page", isPresented: $display.isAskingForPage) { pageQuestion }
            .onChange(of: display.isAskingForPage) { _, isAsking in
                if isAsking { pageName = "" }
            }
    }

    @ViewBuilder private var pages: some View {
        if let shown {
            PDFPages(shown: shown, model: model, layout: preferences.layout, isInverted: isInverted, touch: touch)
                .environment(\.followLink, followLink)
                // White minus a colour is the opposite colour.
                .overlay { Color.white.blendMode(.difference).opacity(isInverted ? 1 : 0).allowsHitTesting(false) }
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder private var pageQuestion: some View {
        TextField("1 to \(model.info.pageCount)", text: $pageName)
            .keyboardType(model.info.labels == nil ? .numberPad : .default)
        Button("Cancel", role: .cancel) {}
        Button("Go") {
            if !model.go(toPageNamed: pageName) { model.problem = "There is no page \"\(pageName)\"." }
        }
    }

    private var isInverted: Bool { preferences.paper.isInverted(inDarkMode: colorScheme == .dark) }

    /// The screen has a document of its own, next to the one in which the search runs.
    private func show() async {
        guard let stage = model.stage, let file = stage.file as? any PDFDrawing else { return }
        let document = await model.attempt { try await file.document() }
        if let document, stage.id == model.stage?.id { shown = PDFPages.Shown(stage: stage, document: document) }
    }

    /// Whether the list of results is open.
    private var showsResults: Binding<Bool> {
        Binding { display.showsPanel && display.panel == .results } set: { isShown in
            if isShown { display.panel = .results }
            display.showsPanel = isShown
        }
    }

    // MARK: Touches without a tool

    private func touch(_ page: PDFPageID, _ point: PDFPoint) {
        Task {
            // The first touch can come while the file is still being examined. A file that cannot be changed has
            // nothing to touch.
            guard let stage = model.stage, let editor = try? await stage.ready(), stage.id == model.stage?.id else {
                return
            }
            if let mark = editor.mark(at: point, on: page, tolerance: 8), case .note = mark.content {
                display.sheet = .note(mark)
            } else if let (field, place) = editor.contents.form.field(at: point, page: page.value) {
                await fill(field, at: place)
            }
        }
    }

    /// Buttons change at once. Everything else is filled in beside the page.
    private func fill(_ field: PDFField, at place: PDFField.Place) async {
        guard field.canFill || field.kind == .signature,
              let editor = await model.attempt({ try await model.prepare(for: .filling) }) else { return }
        if field.kind == .signature {
            display.sheet = .signatures(place)
        } else if !editor.press(field, at: place) {
            display.field = field.name
            display.panel = .form
            display.showsPanel = true
        }
    }
}

// MARK: Messages

/// What is being done, and what the user should know, above the lower edge.
struct PDFMessages: View {
    let model: PDFModel

    var body: some View {
        VStack(spacing: 2) {
            if let notice = model.notice {
                HStack(alignment: .top, spacing: 12) {
                    Text(notice)
                        .font(.subheadline)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    Button("Close the message", systemImage: "xmark.circle.fill") { model.notice = nil }
                        .labelStyle(.iconOnly)
                        .font(.title2)
                        .foregroundStyle(Theme.quiet)
                        .frame(minWidth: 44, minHeight: 44)
                }
                .floatingBar()
                .task(id: notice) { AccessibilityNotification.Announcement(notice).post() }
            }
            JobBar(center: model.context.jobs)
        }
        .animation(.snappy, value: model.notice)
    }
}
