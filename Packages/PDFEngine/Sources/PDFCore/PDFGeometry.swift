import Foundation

/// A place on a page in the units of the PDF standard (1/72 inch), counted from the lower left corner.
public struct PDFPoint: Hashable, Codable, Sendable {
    public let x, y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: PDFPoint) -> Double {
        hypot(x - other.x, y - other.y)
    }

    /// How far the nearest place on the straight line between two points is away.
    public func distance(toLineFrom start: PDFPoint, to end: PDFPoint) -> Double {
        let length = start.distance(to: end)
        guard length > 0 else { return distance(to: start) }
        let along = ((x - start.x) * (end.x - start.x) + (y - start.y) * (end.y - start.y)) / (length * length)
        let part = min(max(along, 0), 1)
        return distance(to: PDFPoint(x: start.x + part * (end.x - start.x), y: start.y + part * (end.y - start.y)))
    }
}

public struct PDFSize: Hashable, Sendable {
    public let width, height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public struct PDFArea: Hashable, Codable, Sendable {
    public let x, y, width, height: Double

    /// A negative width or height means the other direction.
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = min(x, x + width)
        self.y = min(y, y + height)
        self.width = abs(width)
        self.height = abs(height)
    }

    /// The area between two opposite corners.
    public init(from start: PDFPoint, to end: PDFPoint) {
        self.init(x: start.x, y: start.y, width: end.x - start.x, height: end.y - start.y)
    }

    /// The smallest area around all points. Nil without points.
    public init?(around points: [PDFPoint]) {
        guard let first = points.first else { return nil }
        let (low, high) = points.reduce((first, first)) { ends, point in
            (
                PDFPoint(x: min(ends.0.x, point.x), y: min(ends.0.y, point.y)),
                PDFPoint(x: max(ends.1.x, point.x), y: max(ends.1.y, point.y))
            )
        }
        self.init(from: low, to: high)
    }

    public var right: Double { x + width }
    public var top: Double { y + height }
    public var center: PDFPoint { PDFPoint(x: x + width / 2, y: y + height / 2) }

    public func contains(_ point: PDFPoint) -> Bool {
        (x...right).contains(point.x) && (y...top).contains(point.y)
    }

    /// Larger on every side, or smaller with a negative number. Never less than nothing.
    public func grown(by distance: Double) -> PDFArea { grown(x: distance, y: distance) }

    public func grown(x distanceX: Double, y distanceY: Double) -> PDFArea {
        let horizontal = max(distanceX, -width / 2), vertical = max(distanceY, -height / 2)
        return PDFArea(
            x: x - horizontal, y: y - vertical, width: width + 2 * horizontal, height: height + 2 * vertical
        )
    }

    public func moved(x distanceX: Double, y distanceY: Double) -> PDFArea {
        PDFArea(x: x + distanceX, y: y + distanceY, width: width, height: height)
    }

    /// The same size, moved until it lies inside. What is larger than `area` starts at its left and upper edge.
    public func moved(inside area: PDFArea) -> PDFArea {
        let newX = max(area.x, min(x, area.right - width))
        let newY = height > area.height ? area.top - height : max(area.y, min(y, area.top - height))
        return PDFArea(x: newX, y: newY, width: width, height: height)
    }

    public func united(with other: PDFArea) -> PDFArea {
        PDFArea(
            from: PDFPoint(x: min(x, other.x), y: min(y, other.y)),
            to: PDFPoint(x: max(right, other.right), y: max(top, other.top))
        )
    }

    /// Nil when the two do not touch.
    public func intersection(with other: PDFArea) -> PDFArea? {
        let low = PDFPoint(x: max(x, other.x), y: max(y, other.y))
        let high = PDFPoint(x: min(right, other.right), y: min(top, other.top))
        return low.x < high.x && low.y < high.y ? PDFArea(from: low, to: high) : nil
    }

    /// The place at a part of the width and of the height, both from 0 to 1.
    public func point(at part: PDFPoint) -> PDFPoint {
        PDFPoint(x: x + part.x * width, y: y + part.y * height)
    }

    /// The opposite: where a place lies as a part of the width and of the height.
    public func part(of point: PDFPoint) -> PDFPoint {
        PDFPoint(x: width > 0 ? (point.x - x) / width : 0, y: height > 0 ? (point.y - y) / height : 0)
    }
}

// MARK: Turned pages

/// A page can be turned clockwise by 90, 180 or 270 degrees when it is shown. Something that shall stand upright on
/// the screen is then turned the other way on the page.
extension PDFArea {
    /// The area of something with this size whose upper left corner is here, as people see it.
    public init(upperLeft corner: PDFPoint, width: Double, height: Double, turn: Int) {
        switch turn {
        case 90: self.init(x: corner.x, y: corner.y, width: height, height: width)
        case 180: self.init(x: corner.x - width, y: corner.y, width: width, height: height)
        case 270: self.init(x: corner.x - height, y: corner.y - width, width: height, height: width)
        default: self.init(x: corner.x, y: corner.y - height, width: width, height: height)
        }
    }

    public func upperLeft(turn: Int) -> PDFPoint {
        switch turn {
        case 90: PDFPoint(x: x, y: y)
        case 180: PDFPoint(x: right, y: y)
        case 270: PDFPoint(x: right, y: top)
        default: PDFPoint(x: x, y: top)
        }
    }

    /// Lower left, lower right, upper right and upper left, as people see them.
    public func corners(turn: Int) -> [PDFPoint] {
        let corner = upperLeft(turn: turn), size = size(turn: turn)
        return [(0, size.height), (size.width, size.height), (size.width, 0), (0, 0)].map {
            corner.moved(right: $0, down: $1, turn: turn)
        }
    }

    /// The place at a part of the width and of the height, counted from the lower left corner as people see it.
    public func point(at part: PDFPoint, turn: Int) -> PDFPoint {
        let size = size(turn: turn)
        return upperLeft(turn: turn).moved(right: part.x * size.width, down: (1 - part.y) * size.height, turn: turn)
    }

    /// Width and height as people see them.
    public func size(turn: Int) -> PDFSize {
        turn % 180 == 0 ? PDFSize(width: width, height: height) : PDFSize(width: height, height: width)
    }

    /// The other corners follow from the center and the size.
    public init(center: PDFPoint, width: Double, height: Double, turn: Int = 0) {
        // Lying on its side, the width is the height.
        let size = PDFArea(x: 0, y: 0, width: width, height: height).size(turn: turn)
        self.init(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}

extension PDFPoint {
    /// Some way to the right and down, as people see it on a turned page.
    public func moved(right: Double, down: Double = 0, turn: Int) -> PDFPoint {
        switch turn {
        case 90: PDFPoint(x: x + down, y: y + right)
        case 180: PDFPoint(x: x - right, y: y + down)
        case 270: PDFPoint(x: x - down, y: y - right)
        default: PDFPoint(x: x + right, y: y - down)
        }
    }

    /// How far this point lies to the right of another one, as people see it.
    public func distance(rightOf other: PDFPoint, turn: Int) -> Double {
        switch turn {
        case 90: y - other.y
        case 180: other.x - x
        case 270: other.y - y
        default: x - other.x
        }
    }

    /// How far this point lies below another one, as people see it.
    public func distance(below other: PDFPoint, turn: Int) -> Double {
        switch turn {
        case 90: x - other.x
        case 180: y - other.y
        case 270: other.x - x
        default: other.y - y
        }
    }

    /// The nearest place inside an area.
    public func moved(inside area: PDFArea) -> PDFPoint {
        PDFPoint(x: min(max(x, area.x), area.right), y: min(max(y, area.y), area.top))
    }
}

/// Red, green, blue and opacity, from 0 to 1.
public struct PDFColor: Hashable, Codable, Sendable {
    public let red, green, blue, opacity: Double

    public init(red: Double, green: Double, blue: Double, opacity: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.opacity = opacity
    }

    public func with(opacity: Double) -> PDFColor {
        PDFColor(red: red, green: green, blue: blue, opacity: opacity)
    }

    public static let black = PDFColor(red: 0.1, green: 0.1, blue: 0.12)
    public static let red = PDFColor(red: 0.84, green: 0.16, blue: 0.16)
    public static let orange = PDFColor(red: 0.95, green: 0.55, blue: 0.1)
    public static let yellow = PDFColor(red: 1, green: 0.85, blue: 0.2)
    public static let green = PDFColor(red: 0.3, green: 0.7, blue: 0.35)
    public static let blue = PDFColor(red: 0.13, green: 0.4, blue: 0.85)
    public static let violet = PDFColor(red: 0.55, green: 0.3, blue: 0.75)
    public static let all = [black, red, orange, yellow, green, blue, violet]
}
