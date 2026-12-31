import Foundation
import SlideCore

/// Places on a slide: what somebody touches, and what happens when they pull at it. All in points of the slide.
enum SlideHandle: Hashable, CaseIterable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    case rotation

    static let corners: [SlideHandle] = [.topLeft, .topRight, .bottomRight, .bottomLeft]

    /// From -1 (left, top) to 1 (right, bottom).
    var side: (x: Double, y: Double) {
        switch self {
        case .topLeft: (-1, -1)
        case .top, .rotation: (0, -1)
        case .topRight: (1, -1)
        case .right: (1, 0)
        case .bottomRight: (1, 1)
        case .bottom: (0, 1)
        case .bottomLeft: (-1, 1)
        case .left: (-1, 0)
        }
    }

    var isCorner: Bool { Self.corners.contains(self) }
}

extension SlideFrame {
    /// A point of the shape on the slide. `x` and `y` go from -1 to 1.
    func place(_ x: Double, _ y: Double, beyond: Double = 0) -> CGPoint {
        let across = x * width / 2, down = y * height / 2 + (y < 0 ? -beyond : beyond), angle = rotation * .pi / 180
        let step = Self.turned(across, down, angle)
        return CGPoint(x: Double(center.x) + step.x, y: Double(center.y) + step.y)
    }

    private static func turned(_ x: Double, _ y: Double, _ angle: Double) -> (x: Double, y: Double) {
        (x * cos(angle) - y * sin(angle), x * sin(angle) + y * cos(angle))
    }

    /// How near a finger has to be to a handle. In a small shape the handles must not cover its middle, because a pull
    /// there moves the shape.
    func reach(ofHandlesAt point: CGPoint, usual: Double, _ scale: Double) -> Double {
        contains(point) ? min(usual, min(width, height) * scale / 4) : usual
    }

    /// - Parameters:
    ///   - finger: where the handle should go.
    ///   - keepsShape: width and height change together.
    func pulled(_ handle: SlideHandle, to finger: CGPoint, keepsShape: Bool, least: Double = 6) -> SlideFrame {
        if handle == .rotation { return turned(to: finger) }
        let side = handle.side, anchor = place(-side.x, -side.y), angle = rotation * .pi / 180
        // As if the shape stood upright.
        let upright = Self.turned(Double(finger.x - anchor.x), Double(finger.y - anchor.y), -angle)
        let across = upright.x * side.x, down = upright.y * side.y
        var new = self
        // Lines have no height, and they stay lines.
        if side.x != 0 { new.width = max(across, width == 0 ? 0 : least) }
        if side.y != 0 { new.height = max(down, height == 0 ? 0 : least) }
        if keepsShape, handle.isCorner, width > 0, height > 0 {
            let scale = max(new.width / width, new.height / height)
            (new.width, new.height) = (width * scale, height * scale)
        }
        // The other side stays where it is.
        let half = Self.turned(side.x * new.width / 2, side.y * new.height / 2, angle)
        new.x = Double(anchor.x) + half.x - new.width / 2
        new.y = Double(anchor.y) + half.y - new.height / 2
        return new
    }

    /// Near to a right angle, the shape stands upright or lies.
    private func turned(to finger: CGPoint) -> SlideFrame {
        var angle = atan2(Double(finger.x - center.x), Double(center.y - finger.y)) * 180 / .pi
        let quarter = (angle / 45).rounded() * 45
        if abs(angle - quarter) < 4 { angle = quarter }
        var new = self
        new.rotation = (angle < 0 ? angle + 360 : angle).rounded()
        return new
    }

    /// Where a line begins and ends.
    var lineEnds: (start: CGPoint, end: CGPoint) {
        let (x, y) = (isMirrored ? 1.0 : -1.0, isUpsideDown ? 1.0 : -1.0)
        return (place(x, y), place(-x, -y))
    }

    static func line(from start: CGPoint, to end: CGPoint) -> SlideFrame {
        var frame = SlideFrame(
            x: Double(min(start.x, end.x)), y: Double(min(start.y, end.y)), width: Double(abs(end.x - start.x)),
            height: Double(abs(end.y - start.y))
        )
        frame.isMirrored = end.x < start.x
        frame.isUpsideDown = end.y < start.y
        return frame
    }

    func moved(by step: CGSize) -> SlideFrame {
        var new = self
        (new.x, new.y) = (x + step.width, y + step.height)
        return new
    }
}

/// Lines that appear when a shape stands exactly beside another one, or in the middle.
struct SlideGuides: Equatable, Sendable {
    /// From the left side, and from the top.
    var vertical: [Double] = []
    var horizontal: [Double] = []

    /// - Parameter reach: how near is near enough.
    static func snapped(
        _ frame: SlideFrame, to others: [CGRect], on size: CGSize, reach: Double
    ) -> (frame: SlideFrame, guides: SlideGuides) {
        let area = frame.bounds
        var columns: [CGFloat] = [0, size.width / 2, size.width], rows: [CGFloat] = [0, size.height / 2, size.height]
        for other in others {
            columns += [other.minX, other.midX, other.maxX]
            rows += [other.minY, other.midY, other.maxY]
        }
        let across = nearest([area.minX, area.midX, area.maxX], columns, reach)
        let down = nearest([area.minY, area.midY, area.maxY], rows, reach)
        let new = frame.moved(by: CGSize(width: across?.step ?? 0, height: down?.step ?? 0))
        return (new, SlideGuides(
            vertical: across.map { [$0.place] } ?? [], horizontal: down.map { [$0.place] } ?? []
        ))
    }

    private static func nearest(
        _ own: [CGFloat], _ others: [CGFloat], _ reach: Double
    ) -> (step: Double, place: Double)? {
        var best: (step: Double, place: Double)?
        for place in own {
            for other in others {
                let step = Double(other - place)
                if abs(step) <= reach, abs(step) < abs(best?.step ?? .infinity) { best = (step, Double(other)) }
            }
        }
        return best
    }
}

extension SlideScene {
    /// What lies at a place, the front one first.
    /// - Parameter reach: a finger is not exact.
    func item(at point: CGPoint, reach: Double) -> SlideItem? {
        let front = Array(items.reversed())
        return front.first { $0.frame.contains(point, margin: $0.isThin ? reach : 0) }
            ?? front.first { $0.frame.contains(point, margin: reach / 2) }
    }

    /// The cell of a table. `heights`: as they are shown, because long texts need more room.
    static func cell(
        at point: CGPoint, of table: SlideTable, in frame: SlideFrame, heights: [Double]
    ) -> (row: Int, column: Int)? {
        let place = frame.local(point)
        guard let row = index(of: place.y, in: heights), var column = index(of: place.x, in: table.columns),
            table.cells.indices.contains(row) else { return nil }
        let cells = table.cells[row]
        // A wide cell covers those beside it.
        while column > 0, cells.indices.contains(column), cells[column].isCovered { column -= 1 }
        return cells.indices.contains(column) ? (row, column) : nil
    }

    private static func index(of place: Double, in sizes: [Double]) -> Int? {
        var end = 0.0
        for (index, size) in sizes.enumerated() {
            end += size
            if place < end { return place >= end - size ? index : nil }
        }
        return nil
    }
}

extension SlideItem {
    /// Lines are hard to touch.
    var isThin: Bool { frame.width < 12 || frame.height < 12 }

    /// Whether somebody can write in it.
    var takesText: Bool { content == .shape && !isConnector }

    /// What a voice says about it.
    var spoken: String {
        if let explanation, !explanation.isEmpty { return explanation }
        if let text = text?.text, !text.isEmpty { return text }
        if let prompt = placeholder?.prompt.text, !prompt.isEmpty { return prompt }
        return name.isEmpty ? "Shape" : name
    }
}
