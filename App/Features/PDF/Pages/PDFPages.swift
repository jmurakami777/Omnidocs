import PDFCore
import PDFEngine
import PDFKit
import SwiftUI

/// The pages, drawn by PDFKit, with everything that the user has put on them.
struct PDFPages: UIViewRepresentable {
    /// One version of the file, and a document of its own for the screen.
    struct Shown {
        let stage: PDFStage
        let document: PDFDocument
    }

    let shown: Shown
    let model: PDFModel
    let layout: PDFPreferences.Layout
    let isInverted: Bool
    /// Tells where the user has touched a page without a tool.
    let touch: (PDFPageID, PDFPoint) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = "pages"
        view.delegate = context.coordinator
        // It is asked as soon as there is a document.
        view.pageOverlayViewProvider = context.coordinator
        context.coordinator.follow(view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.followLink = context.environment.followLink
        context.coordinator.update(view, to: self)
    }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }
}

extension PDFPages {
    /// What the view has to follow. Compared, so that nothing happens without a reason.
    fileprivate struct State: Equatable {
        let stage: PDFStage.ID
        let layout: PDFPreferences.Layout
        let isInverted: Bool
        let jump: PDFModel.Jump
        let hits: [PDFHit]
        let hit: PDFHit?
    }

    @MainActor
    final class Coordinator: NSObject, PDFViewDelegate, UIGestureRecognizerDelegate {
        var followLink: @MainActor (URL) -> Void = { _ in }
        private var pages: PDFPages
        private weak var view: PDFView?
        private var state: State?
        private var display: PDFPageDisplay?
        private var overlays: [PDFPageID: PDFPageOverlay] = [:]
        /// While the view is arranged anew, it is on pages that the user did not choose.
        private var arrangements = 0

        fileprivate init(_ pages: PDFPages) {
            self.pages = pages
        }

        private var editor: PDFEditor? { pages.shown.stage.editor }

        func follow(_ view: PDFView) {
            self.view = view
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: view)
            center.addObserver(self, selector: #selector(zoomChanged), name: .PDFViewScaleChanged, object: view)
            let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
            tap.delegate = self
            tap.cancelsTouchesInView = false
            view.addGestureRecognizer(tap)
        }

        func update(_ view: PDFView, to pages: PDFPages) {
            self.pages = pages
            // The next version can be there already, while its document is still being opened.
            let isCurrent = pages.shown.stage.id == pages.model.stage?.id
            show(State(
                stage: pages.shown.stage.id,
                // Pages that turn under a finger get in the way of every tool.
                layout: pages.layout == .onePage && editor?.tool != nil ? .continuous : pages.layout,
                isInverted: pages.isInverted, jump: isCurrent ? pages.model.jump : state?.jump ?? pages.model.jump,
                hits: isCurrent ? pages.model.search.hits : [], hit: isCurrent ? pages.model.search.current : nil
            ), in: view)
            showMarks(in: view)
        }

        // MARK: Pages

        private func show(_ next: State, in view: PDFView) {
            let old = state
            if next == old { return }
            state = next
            if next.isInverted != old?.isInverted {
                // Inverted, this light grey becomes the dark desk.
                view.backgroundColor = next.isInverted ? UIColor(white: 0.92, alpha: 1) : UIColor(Theme.desk)
            }
            let isNew = next.stage != old?.stage, isArranged = next.layout != old?.layout
            let isMoved = isNew || isArranged || next.jump != old?.jump
            let page = next.jump != old?.jump ? next.jump.page : pages.model.page
            // The part of the page that the user sees stays, although the document is another one.
            let place = isNew && old != nil ? view.currentDestination?.point : nil
            arrangements += 1
            if isNew { open(pages.shown.document, in: view) }
            if isArranged { arrange(view, next.layout) }
            // A view that has just been made or arranged has no size yet.
            Task {
                if next.hit != old?.hit || next.hits.count != old?.hits.count { mark(next, in: view) }
                if isMoved, let page = view.document?.page(at: page) {
                    if let place { view.go(to: PDFDestination(page: page, at: place)) } else { view.go(to: page) }
                }
                arrangements -= 1
            }
        }

        private func open(_ document: PDFDocument, in view: PDFView) {
            let scale = view.scaleFactor, isFitted = view.autoScales || view.document == nil
            overlays = [:]
            display = PDFPageDisplay(document)
            view.document = document
            if !isFitted { view.scaleFactor = scale }
        }

        private func arrange(_ view: PDFView, _ layout: PDFPreferences.Layout) {
            view.usePageViewController(layout == .onePage)
            view.displayMode = switch layout {
            case .continuous: .singlePageContinuous
            case .onePage: .singlePage
            case .twoPages: .twoUpContinuous
            }
            view.autoScales = true
        }

        @objc private func pageChanged() {
            guard arrangements == 0, let view, let document = view.document, let page = view.currentPage
            else { return }
            let index = document.index(for: page), model = pages.model
            // This can happen while SwiftUI updates the view.
            Task { if model.page != index, state?.stage == model.stage?.id { model.page = index } }
        }

        @objc private func zoomChanged() { overlays.values.forEach { $0.zoomChanged() } }

        // MARK: Search

        private func mark(_ state: State, in view: PDFView) {
            guard let hit = state.hit else {
                view.highlightedSelections = nil
                return
            }
            view.highlightedSelections = state.hits.filter { $0.page == hit.page }.compactMap {
                selection(of: $0, in: view, color: $0.id == hit.id ? .systemOrange : .systemYellow)
            }
            guard let selection = selection(of: hit, in: view, color: .systemOrange) else { return }
            view.go(to: selection)
            pages.model.page = hit.page
        }

        private func selection(of hit: PDFHit, in view: PDFView, color: UIColor) -> PDFSelection? {
            let range = NSRange(location: hit.id.range.lowerBound, length: hit.id.range.count)
            let selection = view.document?.page(at: hit.page)?.selection(for: range)
            selection?.color = color
            return selection
        }

        // MARK: Marks

        private func showMarks(in view: PDFView) {
            let tool = editor?.tool, needsPencil = Self.needsPencil
            // PDFKit sends touches to the overlays only in this mode.
            if view.isInMarkupMode != (tool != nil) { view.isInMarkupMode = tool != nil }
            let fingers = tool?.followsFinger == true && !needsPencil ? 2 : 1
            view.scrollView?.panGestureRecognizer.minimumNumberOfTouches = fingers
            guard let editor else { return }
            let selection = editor.selection, withheld = selection?.canMove == true ? selection : nil
            let changed = display?.show(editor.changes, form: editor.contents.form, except: withheld) ?? []
            changed.forEach { view.annotationsChanged(on: $0) }
            overlays.values.forEach { $0.show(editor, needsPencil: needsPencil) }
        }

        /// The setting "Only draw with Apple Pencil" of the iPad.
        private static var needsPencil: Bool {
            UIDevice.current.userInterfaceIdiom == .pad && UIPencilInteraction.prefersPencilOnlyDrawing
        }

        // MARK: Touches without a tool

        @objc private func tapped(_ tap: UITapGestureRecognizer) {
            guard let view, editor?.tool == nil else { return }
            let place = tap.location(in: view)
            guard let page = view.page(for: place, nearest: false), let document = view.document else { return }
            pages.touch(PDFPageID(document.index(for: page)), PDFPoint(view.convert(place, to: page)))
        }

        /// PDFKit goes on following links and selecting words.
        func gestureRecognizer(
            _ recognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        // SAFETY: PDFView calls its delegate on the main thread only.
        nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
            MainActor.assumeIsolated { followLink(url) }
        }
    }
}

// MARK: Overlays

// SAFETY: PDFView asks for overlays on the main thread only. Swift checks this again when the app runs.
extension PDFPages.Coordinator: @preconcurrency PDFPageOverlayViewProvider {
    func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
        guard let document = view.document else { return nil }
        let id = PDFPageID(document.index(for: page)), overlay = overlays[id] ?? PDFPageOverlay(page, id: id)
        overlays[id] = overlay
        overlay.show(editor, needsPencil: Self.needsPencil)
        return overlay
    }

    func pdfView(_ pdfView: PDFView, willEndDisplayingOverlayView overlayView: UIView, for page: PDFPage) {
        guard let overlay = overlayView as? PDFPageOverlay, overlays[overlay.id] === overlay else { return }
        overlays[overlay.id] = nil
    }
}

extension PDFView {
    /// The view that moves the pages. PDFKit does not offer it.
    fileprivate var scrollView: UIScrollView? {
        var view = documentView?.superview
        while let next = view, next !== self {
            if let scrollView = next as? UIScrollView { return scrollView }
            view = next.superview
        }
        return nil
    }
}
