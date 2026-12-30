#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// A place on the slide in points. First the shape is mirrored, then it is turned around its middle.
public struct SlideFrame: Hashable, Sendable {
    public var x, y, width, height: Double
    /// Clockwise in degrees.
    public var rotation = 0.0
    public var isMirrored = false
    public var isUpsideDown = false

    public init(x: Double, y: Double, width: Double, height: Double, rotation: Double = 0) {
        (self.x, self.y, self.width, self.height, self.rotation) = (x, y, width, height, rotation)
    }

    public var size: CGSize { CGSize(width: width, height: height) }
    public var center: CGPoint { CGPoint(x: x + width / 2, y: y + height / 2) }

    /// The area on the slide that it needs, also when it is turned.
    public var bounds: CGRect {
        let angle = rotation * .pi / 180, (wide, high) = (abs(cos(angle)), abs(sin(angle)))
        let (across, down) = (width * wide + height * high, width * high + height * wide)
        return CGRect(x: center.x - across / 2, y: center.y - down / 2, width: across, height: down)
    }

    /// Whether a point of the slide lies in it.
    public func contains(_ point: CGPoint, margin: Double = 0) -> Bool {
        let point = local(point)
        return point.x >= -margin && point.x <= width + margin && point.y >= -margin && point.y <= height + margin
    }

    /// A point of the slide, seen from the upper left corner of the turned shape.
    public func local(_ point: CGPoint) -> CGPoint {
        let turned = Self.turned(point, around: center, by: -rotation)
        return CGPoint(x: turned.x - x, y: turned.y - y)
    }

    static func turned(_ point: CGPoint, around center: CGPoint, by degrees: Double) -> CGPoint {
        let angle = degrees * .pi / 180, (x, y) = (point.x - center.x, point.y - center.y)
        return CGPoint(x: center.x + x * cos(angle) - y * sin(angle), y: center.y + x * sin(angle) + y * cos(angle))
    }
}

public struct SlidePlaceholder: Equatable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case title, ctrTitle, subTitle, body, obj, pic, chart, tbl, dgm, media, clipArt, dt, ftr, sldNum, hdr, sldImg

        public var isTitle: Bool { self == .title || self == .ctrTitle }
        /// Date, footer and number.
        public var isSmall: Bool { self == .dt || self == .ftr || self == .sldNum }
    }

    public let kind: Kind
    let index: Int
    /// What the layout says there, such as "Click to add title".
    public internal(set) var prompt = SlideText()
}

/// One thing on a slide with its final look.
public struct SlideItem: Identifiable, Equatable, Sendable {
    public enum Content: Equatable, Sendable {
        case shape
        case picture(SlideFill.Picture)
        case table(SlideTable)
        case chart(PartName)
        case group([SlideItem])
        /// The app cannot show it, and tells what is there.
        case other(String)
    }

    public let id: Int
    public let name: String
    /// For people who cannot see the picture.
    public let explanation: String?
    public internal(set) var frame: SlideFrame
    public internal(set) var content: Content
    public internal(set) var paths: [SlidePath] = []
    public internal(set) var fill = SlideFill.none
    public internal(set) var line: SlideLine?
    public internal(set) var shadow: SlideShadow?
    public internal(set) var text: SlideText?
    /// The place of the text, from the upper left corner of the shape.
    public internal(set) var textBox = CGRect.zero
    public internal(set) var placeholder: SlidePlaceholder?
    /// Between two shapes. It has no text and no area.
    public internal(set) var isConnector = false

    /// Shown only while somebody works on the slide.
    public var isEmptyPlaceholder: Bool {
        placeholder != nil && content == .shape && text?.isEmpty != false
    }

    public var children: [SlideItem] { if case .group(let children) = content { children } else { [] } }
}

public struct SlideTable: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public internal(set) var text: SlideText
        public internal(set) var fill: SlideFill
        public internal(set) var left, top, right, bottom: SlideLine?
        /// How many columns and rows it covers.
        public let columns, rows: Int
        /// Another cell covers it.
        public let isCovered: Bool
    }

    public let columns: [Double]
    /// The least height. More text makes a row higher.
    public let rows: [Double]
    public let cells: [[Cell]]
}

/// Everything on a slide, from back to front.
public struct SlideScene: Equatable, Sendable {
    public let size: CGSize
    public let background: SlideFill
    /// From the layout and the master. They are the same on many slides and cannot be changed there.
    public let behind: [SlideItem]
    public let items: [SlideItem]

    /// Also inside of groups.
    public func item(_ id: Int) -> SlideItem? { Self.item(id, in: items) }

    private static func item(_ id: Int, in items: [SlideItem]) -> SlideItem? {
        for item in items {
            if item.id == id { return item }
            if let found = self.item(id, in: item.children) { return found }
        }
        return nil
    }

    /// All words of the slide, the title first.
    public var texts: [String] {
        func texts(_ items: [SlideItem]) -> [String] {
            items.flatMap { item -> [String] in
                if case .table(let table) = item.content { return table.cells.flatMap { $0.map(\.text.text) } }
                return [item.text?.text ?? ""] + texts(item.children)
            }
        }
        return texts(items.filter { $0.placeholder?.kind.isTitle == true })
            + texts(items.filter { $0.placeholder?.kind.isTitle != true })
    }

    public var title: String? {
        items.first { $0.placeholder?.kind.isTitle == true }?.text.map(\.text).flatMap { $0.isEmpty ? nil : $0 }
    }
}
