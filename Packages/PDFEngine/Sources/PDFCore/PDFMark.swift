import Foundation

/// A page of the file on the screen. It keeps its number when it is moved.
public struct PDFPageID: Hashable, Sendable {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }
}

/// One movement of a pen. The points are parts of the area that the drawing fills, so that it can be moved and
/// made larger without calculating them again.
public struct PDFStroke: Hashable, Codable, Sendable {
    public let points: [PDFPoint]
    /// As a part of the width of the area.
    public let width: Double

    public init(points: [PDFPoint], width: Double) {
        self.points = points
        self.width = width
    }
}

/// Something that somebody has put on a page. PDF calls it an annotation.
public struct PDFMark: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        /// Over, under or through text, with one area for each line.
        case highlight([PDFArea])
        case underline([PDFArea])
        case strikeout([PDFArea])
        /// A small sign that shows a text when it is touched.
        case note(String)
        case text(String, size: Double)
        case rectangle
        case ellipse
        /// Both ends are parts of the area.
        case line(from: PDFPoint, to: PDFPoint, hasArrow: Bool)
        case drawing([PDFStroke])
        case stamp(String)
        /// What is going to be removed for good, with everything under it. Until then only the app knows of it.
        case cover([PDFArea])
        /// Of a kind that OmniDocs cannot change. It can only be deleted.
        case other(String)
    }

    /// Where it stands in the file that was opened. Nil for a new one.
    public struct Origin: Hashable, Sendable {
        public let page: PDFPageID
        /// Among all annotations of the page.
        public let index: Int

        public init(page: PDFPageID, index: Int) {
            self.page = page
            self.index = index
        }
    }

    public let id: UUID
    public let page: PDFPageID
    public let content: Content
    public let area: PDFArea
    public let color: PDFColor
    /// In the units of the page. Without meaning for text, notes and stamps.
    public let lineWidth: Double
    /// How far a text or a stamp is turned against the clock, so that it stands upright on a turned page: 0, 90,
    /// 180 or 270 degrees.
    public let turn: Int
    public let origin: Origin?
    /// Whether the file has a picture of it, which readers show.
    public let hasLook: Bool

    /// So that OmniDocs knows its own stamps again. All others are pictures that it cannot change.
    public static let stampSubject = "OmniDocs stamp"

    public init(
        id: UUID = UUID(), page: PDFPageID, content: Content, area: PDFArea, color: PDFColor, lineWidth: Double = 1,
        turn: Int = 0, origin: Origin? = nil, hasLook: Bool = false
    ) {
        self.id = id
        self.page = page
        self.content = content
        self.area = area
        self.color = color
        self.lineWidth = lineWidth
        self.turn = turn
        self.origin = origin
        self.hasLook = hasLook
    }
}

// MARK: Changing

extension PDFMark {
    /// Text cannot take its highlight along.
    public var canMove: Bool {
        switch content {
        case .highlight, .underline, .strikeout, .cover, .other: false
        default: true
        }
    }

    /// Whether width and height belong together.
    public var keepsItsShape: Bool {
        switch content {
        case .drawing, .stamp: true
        default: false
        }
    }

    public var hasColor: Bool {
        switch content {
        case .cover, .other: false
        default: true
        }
    }

    /// Whether this is only a wish: what lies under it is going to be removed.
    public var isCover: Bool {
        if case .cover = content { true } else { false }
    }

    /// The words of a note, a text or a stamp.
    public var text: String? {
        switch content {
        case .note(let text), .text(let text, _), .stamp(let text): text
        default: nil
        }
    }

    public func with(color: PDFColor) -> PDFMark {
        copy(color: color.with(opacity: self.color.opacity))
    }

    public func with(lineWidth: Double) -> PDFMark {
        guard case .drawing(let strokes) = content, area.width > 0 else { return copy(lineWidth: lineWidth) }
        let part = lineWidth / area.width
        return copy(
            content: .drawing(strokes.map { PDFStroke(points: $0.points, width: part) }), lineWidth: lineWidth
        )
    }

    public func with(text: String) -> PDFMark {
        switch content {
        case .note: copy(content: .note(text))
        case .text(_, let size): copy(content: .text(text, size: size))
        case .stamp: copy(content: .stamp(text))
        default: self
        }
    }

    public func with(textSize: Double) -> PDFMark {
        guard case .text(let text, _) = content else { return self }
        return copy(content: .text(text, size: textSize))
    }

    /// The lines of a drawing become thicker when it grows.
    public func with(area: PDFArea) -> PDFMark {
        guard case .drawing = content, self.area.width > 0 else { return copy(area: area) }
        return copy(area: area, lineWidth: lineWidth * area.width / self.area.width)
    }

    /// The same thing a little further down, as a new one.
    public func duplicate(inside page: PDFArea) -> PDFMark {
        let corner = area.upperLeft(turn: turn), next = corner.moved(right: 14, down: 14, turn: turn)
        let moved = area.moved(x: next.x - corner.x, y: next.y - corner.y).moved(inside: page)
        return PDFMark(page: self.page, content: content, area: moved, color: color, lineWidth: lineWidth, turn: turn)
    }

    /// The same mark after its page got another number.
    public func with(page: PDFPageID) -> PDFMark { copy(page: page) }

    func with(content: Content, area: PDFArea) -> PDFMark { copy(content: content, area: area) }

    private func copy(
        page: PDFPageID? = nil, content: Content? = nil, area: PDFArea? = nil, color: PDFColor? = nil,
        lineWidth: Double? = nil
    ) -> PDFMark {
        PDFMark(
            id: id, page: page ?? self.page, content: content ?? self.content, area: area ?? self.area,
            color: color ?? self.color, lineWidth: lineWidth ?? self.lineWidth, turn: turn, origin: origin,
            hasLook: hasLook
        )
    }
}

// MARK: Drawing

extension PDFMark {
    /// Nil when nothing was drawn.
    /// - Parameter strokes: the points on the page.
    public static func drawing(
        _ strokes: [[PDFPoint]], on page: PDFPageID, color: PDFColor, lineWidth: Double
    ) -> PDFMark? {
        let strokes = strokes.map { simplified($0, tolerance: 0.15) }
        guard let ends = PDFArea(around: strokes.flatMap(\.self)) else { return nil }
        // A dot and a straight line need some room, too.
        let area = ends.grown(by: lineWidth / 2 + 1)
        let parts = strokes.filter { !$0.isEmpty }.map { points in
            PDFStroke(points: points.map(area.part), width: lineWidth / area.width)
        }
        return PDFMark(page: page, content: .drawing(parts), area: area, color: color, lineWidth: lineWidth)
    }

    /// The same drawing somewhere else, such as a stored signature.
    /// - Parameter turn: that of the page, so that the drawing stands upright.
    public static func drawing(
        _ strokes: [PDFStroke], ratio: Double, width: Double, around center: PDFPoint, on page: PDFPageID,
        turn: Int = 0, color: PDFColor
    ) -> PDFMark {
        let area = PDFArea(center: center, width: width, height: width / max(ratio, 0.05), turn: turn)
        let turned = strokes.map { stroke in
            PDFStroke(
                points: stroke.points.map { area.part(of: area.point(at: $0, turn: turn)) },
                width: stroke.width * width / area.width
            )
        }
        return PDFMark(
            page: page, content: .drawing(turn == 0 ? strokes : turned), area: area, color: color,
            lineWidth: (strokes.first?.width ?? 0) * width, turn: turn
        )
    }

    /// Leaves out points that hardly change the line (Ramer, Douglas and Peucker).
    static func simplified(_ points: [PDFPoint], tolerance: Double) -> [PDFPoint] {
        guard points.count > 2 else { return points }
        var isKept = [Bool](repeating: false, count: points.count)
        isKept[0] = true
        isKept[points.count - 1] = true
        var open = [(0, points.count - 1)]
        while let (start, end) = open.popLast() {
            guard end - start > 1 else { continue }
            let distances = (start + 1..<end).map { points[$0].distance(toLineFrom: points[start], to: points[end]) }
            guard let largest = distances.max(), largest > tolerance,
                  let offset = distances.firstIndex(of: largest) else { continue }
            let middle = start + 1 + offset
            isKept[middle] = true
            open += [(start, middle), (middle, end)]
        }
        return zip(points, isKept).filter(\.1).map(\.0)
    }
}

// MARK: Touching

extension PDFMark {
    /// Whether somebody who touches this place means the mark. An empty rectangle is touched at its edge or inside.
    public func isHit(at point: PDFPoint, tolerance: Double) -> Bool {
        guard area.grown(by: tolerance).contains(point) else { return false }
        switch content {
        case .highlight(let areas), .underline(let areas), .strikeout(let areas), .cover(let areas):
            return areas.contains { $0.grown(by: tolerance / 2).contains(point) }
        case .line(let start, let end, _):
            let distance = point.distance(toLineFrom: area.point(at: start), to: area.point(at: end))
            return distance <= tolerance + lineWidth / 2
        case .drawing(let strokes):
            return strokes.contains { isHit($0, at: point, tolerance: tolerance) }
        case .note, .text, .rectangle, .ellipse, .stamp, .other:
            return true
        }
    }

    private func isHit(_ stroke: PDFStroke, at point: PDFPoint, tolerance: Double) -> Bool {
        let points = stroke.points.map(area.point), reach = tolerance + stroke.width * area.width / 2
        guard let first = points.first, points.count > 1 else {
            return points.first.map { $0.distance(to: point) <= reach } ?? false
        }
        return zip([first] + points, points).contains { point.distance(toLineFrom: $0, to: $1) <= reach }
    }
}
