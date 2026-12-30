import SlideCore
import UIKit

/// Makes pictures and PDF pages from slides, away from the main thread.
enum SlideRenderer {
    /// - Parameter width: in points of the screen.
    nonisolated static func image(
        _ deck: Deck, _ slide: Int, scene known: SlideScene? = nil, width: Double, scale: Double,
        pictures: SlidePictures, options: SlidePainter.Options = .init()
    ) async -> UIImage? {
        guard let scene = known ?? deck.scene(of: slide, today: .now), scene.size.width > 0, width > 0 else {
            return nil
        }
        let zoom = width / scene.size.width
        let size = CGSize(width: width, height: scene.size.height * zoom)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = options.onlyItem == nil
        let painter = SlidePainter(deck: deck, slide: slide, pictures: pictures)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.scaleBy(x: zoom, y: zoom)
            painter.paint(scene, in: context.cgContext, options: options)
        }
    }

    /// All slides that are not hidden, one on each page.
    nonisolated static func writePDF(
        _ deck: Deck, title: String, to target: URL, _ progress: ProgressHandler
    ) async throws {
        let shown = deck.slides.filter { !$0.isHidden }, slides = shown.isEmpty ? deck.slides : shown
        let pictures = SlidePictures(), page = CGRect(origin: .zero, size: deck.size)
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "OmniDocs"]
        try UIGraphicsPDFRenderer(bounds: page, format: format).writePDF(to: target) { context in
            for (index, slide) in slides.enumerated() {
                // The file is thrown away when the work was stopped.
                if Task.isCancelled { return }
                context.beginPage()
                autoreleasepool {
                    guard let scene = deck.scene(of: slide.id, today: .now) else { return }
                    SlidePainter(deck: deck, slide: slide.id, pictures: pictures).paint(scene, in: context.cgContext)
                }
                progress(Double(index + 1) / Double(slides.count))
            }
        }
        try Task.checkCancellation()
    }
}

extension SlideTools {
    static let device = SlideTools(measure: .device) { deck, title, target, progress in
        try await SlideRenderer.writePDF(deck, title: title, to: target, progress)
    }
}
