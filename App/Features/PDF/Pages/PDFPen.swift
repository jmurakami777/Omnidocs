import PDFCore
import PencilKit
import UIKit

/// Lets the user draw over a page. Each stroke is handed over as soon as it is finished.
@MainActor
final class PDFPen: NSObject, PKCanvasViewDelegate {
    /// PDFKit needs a moment until it shows a stroke itself.
    private static let pause = Duration.milliseconds(500)

    let canvas = PKCanvasView()
    /// The points in the units of the canvas.
    private let finish: ([CGPoint]) -> Void
    private var isDrawing = false
    /// So many strokes on the canvas are marks on the page already.
    private var handedOver = 0
    private var cleaning: Task<Void, Never>?

    init(finish: @escaping ([CGPoint]) -> Void) {
        self.finish = finish
        super.init()
        canvas.delegate = self
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        // Otherwise black ink is white in dark mode, but the paper stays white.
        canvas.overrideUserInterfaceStyle = .light
    }

    /// - Parameter width: in the units of the canvas.
    func use(_ color: PDFColor, width: Double, needsPencil: Bool) {
        canvas.drawingPolicy = needsPencil ? .pencilOnly : .anyInput
        canvas.tool = PKInkingTool(.monoline, color: UIColor(color), width: width)
    }

    func canvasViewDidBeginUsingTool(_ canvasView: PKCanvasView) {
        isDrawing = true
        cleaning?.cancel()
    }

    func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
        isDrawing = false
        clean()
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        let strokes = canvasView.drawing.strokes
        guard strokes.count > handedOver else { return }
        for stroke in strokes.dropFirst(handedOver) {
            let points = stroke.path.interpolatedPoints(by: .distance(2)).map(\.location)
            finish((points.isEmpty ? stroke.path.map(\.location) : points).map { $0.applying(stroke.transform) })
        }
        handedOver = strokes.count
        clean()
    }

    /// Takes the strokes off the canvas when the page shows them.
    private func clean() {
        cleaning?.cancel()
        cleaning = Task {
            try? await Task.sleep(for: Self.pause)
            if Task.isCancelled || isDrawing { return }
            handedOver = 0
            canvas.drawing = PKDrawing()
        }
    }
}

extension UIColor {
    convenience init(_ color: PDFColor) {
        self.init(red: color.red, green: color.green, blue: color.blue, alpha: color.opacity)
    }
}
