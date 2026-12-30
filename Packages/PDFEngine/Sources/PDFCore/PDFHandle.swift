import Foundation

/// A dot at a selected mark. Whoever drags it changes the size.
public enum PDFHandle: Hashable, Sendable {
    case corner(isRight: Bool, isTop: Bool)
    /// Of a text, as people see it. The words flow into the new width.
    case side(isRight: Bool)
    /// Of a line.
    case end(isLast: Bool)
}

extension PDFMark {
    /// Nobody could touch something smaller again.
    private static let smallestSide = 10.0

    /// All dots, and where they are.
    public var handles: [(handle: PDFHandle, place: PDFPoint)] {
        switch content {
        case .rectangle, .ellipse, .drawing, .stamp:
            return [true, false].flatMap { isTop in
                [false, true].map { isRight in
                    let place = PDFPoint(x: isRight ? area.right : area.x, y: isTop ? area.top : area.y)
                    return (.corner(isRight: isRight, isTop: isTop), place)
                }
            }
        case .text:
            let half = area.size(turn: turn).width / 2
            return [false, true].map { isRight in
                (.side(isRight: isRight), area.center.moved(right: isRight ? half : -half, turn: turn))
            }
        case .line(let start, let end, _):
            return [(.end(isLast: false), area.point(at: start)), (.end(isLast: true), area.point(at: end))]
        case .highlight, .underline, .strikeout, .note, .cover, .other: return []
        }
    }

    /// The mark after somebody has dragged a dot to another place. A text only gets its new width.
    public func dragging(_ handle: PDFHandle, to point: PDFPoint) -> PDFMark {
        switch handle {
        case .corner(let isRight, let isTop): dragging(cornerAt: isRight, isTop, to: point)
        case .side(let isRight): dragging(sideAt: isRight, to: point)
        case .end(let isLast): dragging(endAt: isLast, to: point)
        }
    }

    private func dragging(cornerAt isRight: Bool, _ isTop: Bool, to point: PDFPoint) -> PDFMark {
        // The opposite corner stays where it is.
        let fixed = PDFPoint(x: isRight ? area.x : area.right, y: isTop ? area.y : area.top)
        var width = max(Self.smallestSide, isRight ? point.x - fixed.x : fixed.x - point.x)
        var height = max(Self.smallestSide, isTop ? point.y - fixed.y : fixed.y - point.y)
        if keepsItsShape, area.width > 0, area.height > 0 {
            let factor = max(width / area.width, height / area.height)
            (width, height) = (area.width * factor, area.height * factor)
        }
        return with(area: PDFArea(
            x: fixed.x, y: fixed.y, width: isRight ? width : -width, height: isTop ? height : -height
        ))
    }

    private func dragging(sideAt isRight: Bool, to point: PDFPoint) -> PDFMark {
        let size = area.size(turn: turn), corner = area.upperLeft(turn: turn)
        let distance = point.distance(rightOf: corner, turn: turn)
        let width = max(Self.smallestSide, isRight ? distance : size.width - distance)
        let start = isRight ? corner : corner.moved(right: size.width - width, turn: turn)
        return with(area: PDFArea(upperLeft: start, width: width, height: size.height, turn: turn))
    }

    private func dragging(endAt isLast: Bool, to point: PDFPoint) -> PDFMark {
        guard case .line(let start, let end, let hasArrow) = content else { return self }
        let (content, area) = Self.line(
            from: isLast ? area.point(at: start) : point, to: isLast ? point : area.point(at: end), hasArrow: hasArrow
        )
        return with(content: content, area: area)
    }

    /// A line that is exactly level needs an area, too.
    public static func line(from start: PDFPoint, to end: PDFPoint, hasArrow: Bool) -> (Content, PDFArea) {
        let area = PDFArea(from: start, to: end).grown(by: 1)
        return (.line(from: area.part(of: start), to: area.part(of: end), hasArrow: hasArrow), area)
    }
}
