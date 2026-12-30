import SlideCore
import UIKit

/// The frame around the chosen thing, with points to pull at, and the lines that help to place it.
final class SlideMarksView: UIView {
    /// The room around the slide, because things can lie at its edge.
    static let edge = 60.0
    /// The point for turning is a little farther away.
    static let turnDistance = 30.0

    struct Marks: Equatable {
        var frame: SlideFrame
        /// A line has two ends and nothing else.
        var isLine = false
        var isTyping = false
        var guides = SlideGuides()
    }

    private var marks: Marks?
    private var scale = 1.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ marks: Marks?, scale: Double) {
        guard marks != self.marks || scale != self.scale else { return }
        (self.marks, self.scale) = (marks, scale)
        setNeedsDisplay()
    }

    /// Where the points are on the slide.
    static func places(of marks: Marks, scale: Double) -> [(handle: SlideHandle, place: CGPoint)] {
        if marks.isTyping { return [] }
        if marks.isLine {
            let ends = marks.frame.lineEnds
            return [(.topLeft, ends.start), (.bottomRight, ends.end)]
        }
        return SlideHandle.allCases.map { handle in
            let side = handle.side
            return (handle, marks.frame.place(side.x, side.y, beyond: handle == .rotation ? turnDistance / scale : 0))
        }
    }

    override func draw(_ rect: CGRect) {
        guard let marks, let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: Self.edge, y: Self.edge)
        let color = UIColor.tintColor.cgColor
        context.setStrokeColor(UIColor.systemPink.cgColor)
        context.setLineWidth(1)
        let size = CGSize(width: bounds.width - 2 * Self.edge, height: bounds.height - 2 * Self.edge)
        for x in marks.guides.vertical {
            context.strokeLineSegments(between: [CGPoint(x: x * scale, y: 0), CGPoint(x: x * scale, y: size.height)])
        }
        for y in marks.guides.horizontal {
            context.strokeLineSegments(between: [CGPoint(x: 0, y: y * scale), CGPoint(x: size.width, y: y * scale)])
        }
        func scaled(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x * scale, y: point.y * scale) }
        context.setStrokeColor(color)
        context.setLineWidth(1.5)
        if marks.isLine {
            let ends = marks.frame.lineEnds
            context.strokeLineSegments(between: [scaled(ends.start), scaled(ends.end)])
        } else {
            let corners = SlideHandle.corners.map { scaled(marks.frame.place($0.side.x, $0.side.y)) }
            context.addLines(between: corners)
            context.closePath()
            context.strokePath()
        }
        context.setFillColor(UIColor.white.cgColor)
        for (handle, place) in Self.places(of: marks, scale: scale) {
            let point = scaled(place), radius = handle.isCorner || handle == .rotation ? 6.0 : 4.5
            let circle = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
            context.setFillColor(handle == .rotation ? color : UIColor.white.cgColor)
            context.fillEllipse(in: circle)
            context.strokeEllipse(in: circle)
        }
    }
}
