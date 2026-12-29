import PDFCore
import PDFKit
import SwiftUI

/// The pages, drawn by PDFKit.
struct PDFPages: UIViewRepresentable {
    let document: PDFDocument
    let model: PDFModel
    let layout: PDFPreferences.Layout
    let isInverted: Bool

    /// What the view has to follow. Read here, so that SwiftUI notices a change.
    fileprivate struct Shown: Equatable {
        let layout: PDFPreferences.Layout
        let isInverted: Bool
        let jump: PDFModel.Jump
        let hits: [PDFHit]
        let hit: PDFHit?
    }

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.accessibilityIdentifier = "pages"
        view.delegate = context.coordinator
        view.document = document
        context.coordinator.follow(view)
        return view
    }

    func updateUIView(_ view: PDFView, context: Context) {
        context.coordinator.followLink = context.environment.followLink
        context.coordinator.show(
            Shown(
                layout: layout, isInverted: isInverted, jump: model.jump, hits: model.search.hits,
                hit: model.search.current
            ),
            in: view
        )
    }

    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) {
        NotificationCenter.default.removeObserver(coordinator)
    }

    @MainActor
    final class Coordinator: NSObject, PDFViewDelegate {
        var followLink: @MainActor (URL) -> Void = { _ in }
        private let model: PDFModel
        private weak var view: PDFView?
        private var shown: Shown?

        init(model: PDFModel) {
            self.model = model
        }

        func follow(_ view: PDFView) {
            self.view = view
            NotificationCenter.default.addObserver(
                self, selector: #selector(pageChanged), name: .PDFViewPageChanged, object: view
            )
        }

        fileprivate func show(_ state: Shown, in view: PDFView) {
            let old = shown
            if state == old { return }
            shown = state
            if state.isInverted != old?.isInverted {
                // Inverted, this light grey becomes the dark desk.
                view.backgroundColor = state.isInverted ? UIColor(white: 0.92, alpha: 1) : UIColor(Theme.desk)
            }
            if state.layout != old?.layout { arrange(view, state.layout) }
            // A view that has just been made or arranged has no size yet.
            Task {
                if state.hit != old?.hit || state.hits.count != old?.hits.count { mark(state, in: view) }
                if state.jump != old?.jump || state.layout != old?.layout,
                   let page = view.document?.page(at: state.jump.page) {
                    view.go(to: page)
                }
            }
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

        // MARK: Search

        private func mark(_ state: Shown, in view: PDFView) {
            guard let hit = state.hit else {
                view.highlightedSelections = nil
                return
            }
            view.highlightedSelections = state.hits.filter { $0.page == hit.page }.compactMap {
                selection(of: $0, in: view, color: $0.id == hit.id ? .systemOrange : .systemYellow)
            }
            if let selection = selection(of: hit, in: view, color: .systemOrange) { view.go(to: selection) }
        }

        private func selection(of hit: PDFHit, in view: PDFView, color: UIColor) -> PDFSelection? {
            let range = NSRange(location: hit.id.range.lowerBound, length: hit.id.range.count)
            let selection = view.document?.page(at: hit.page)?.selection(for: range)
            selection?.color = color
            return selection
        }

        // MARK: What the user does

        @objc private func pageChanged() {
            guard let view, let document = view.document, let page = view.currentPage else { return }
            let index = document.index(for: page)
            // This can happen while SwiftUI updates the view.
            Task { if model.page != index { model.page = index } }
        }

        // SAFETY: PDFView calls its delegate on the main thread only.
        nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
            MainActor.assumeIsolated { followLink(url) }
        }
    }
}
