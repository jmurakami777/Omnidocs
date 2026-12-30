import PDFCore
import PDFEngine
import UIKit

/// Draws one mark while it is selected or just being made, so that it follows the finger. It uses the same code as the
/// file, so nothing jumps when the mark goes back to the page.
final class PDFMarkView: UIView {
    /// A large mark on a page that is shown very large would need too much memory.
    private static let mostPixels = 4_000_000.0

    private(set) var mark: PDFMark
    private var placement: PDFPlacement

    /// - Parameter pixels: how many of the screen there are for one unit of the view around this one.
    init(_ mark: PDFMark, _ placement: PDFPlacement, pixels: Double) {
        self.mark = mark
        self.placement = placement
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityIdentifier = "selected mark"
        show(mark, placement, pixels: pixels)
    }

    /// Only for storyboards, which the app does not use.
    required init?(coder: NSCoder) { return nil }

    func show(_ mark: PDFMark, _ placement: PDFPlacement, pixels: Double) {
        self.mark = mark
        self.placement = placement
        accessibilityLabel = "Selected: \(mark.title)"
        frame = placement.place(of: mark.frame).rect
        let size = max(1, bounds.width * bounds.height)
        contentScaleFactor = min(pixels, (Self.mostPixels / size).squareRoot())
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: -frame.minX, y: -frame.minY)
        context.concatenate(placement.transform)
        mark.draw(in: context)
    }
}

extension PDFPlacement {
    /// For drawing in the units of the page.
    fileprivate var transform: CGAffineTransform {
        let start = place(of: PDFPoint(x: 0, y: 0))
        let right = place(of: PDFPoint(x: 1, y: 0)), up = place(of: PDFPoint(x: 0, y: 1))
        return CGAffineTransform(
            a: right.x - start.x, b: right.y - start.y, c: up.x - start.x, d: up.y - start.y, tx: start.x, ty: start.y
        )
    }
}

extension PDFMark {
    /// Whether both are the same picture at the same place.
    func looksLike(_ other: PDFMark) -> Bool {
        content == other.content && area == other.area && color == other.color && lineWidth == other.lineWidth
            && turn == other.turn
    }

    /// What the user calls it.
    var title: String {
        switch content {
        case .highlight: "Highlight"
        case .underline: "Underline"
        case .strikeout: "Strike through"
        case .note: "Note"
        case .text: "Text"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .line(_, _, let hasArrow): hasArrow ? "Arrow" : "Line"
        case .drawing: "Drawing"
        case .stamp: "Stamp"
        case .cover: "Area to black out"
        case .other: "Annotation"
        }
    }
}
