#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// How an area is painted.
public enum SlideFill: Equatable, Sendable {
    public struct Stop: Hashable, Sendable {
        /// From 0 to 1.
        public let place: Double
        public let color: SlideColor
    }

    public struct Gradient: Equatable, Sendable {
        public let stops: [Stop]
        /// Clockwise in degrees, 0 is from left to right. Nil: from the middle to the edges.
        public let angle: Double?
        /// Where the middle is, as parts of the width and height.
        public let center: CGPoint
    }

    public struct Picture: Equatable, Sendable {
        public let part: PartName
        /// What is cut off, as parts of the width and height. Less than 0 leaves an empty edge.
        public let crop: Edges
        /// What is left free in the shape.
        public let inset: Edges
        public let opacity: Double
        /// Nil: one picture that fills everything. Otherwise its size, as a part of its own size.
        public let tile: CGSize?
    }

    case none
    case color(SlideColor)
    case gradient(Gradient)
    case picture(Picture)
}

/// Lengths or parts on all four sides.
public struct Edges: Hashable, Sendable {
    public var left, top, right, bottom: Double

    public init(left: Double = 0, top: Double = 0, right: Double = 0, bottom: Double = 0) {
        (self.left, self.top, self.right, self.bottom) = (left, top, right, bottom)
    }

    /// `l`, `t`, `r` and `b` with parts of the whole.
    init(_ xml: XMLElement?) {
        self.init(
            left: Percent.read(xml?["l"]) ?? 0, top: Percent.read(xml?["t"]) ?? 0, right: Percent.read(xml?["r"]) ?? 0,
            bottom: Percent.read(xml?["b"]) ?? 0
        )
    }
}

public struct SlideLine: Equatable, Sendable {
    public enum Dash: String, Hashable, Sendable {
        case solid, dot, dash, lgDash, dashDot, lgDashDot, lgDashDotDot, sysDot, sysDash, sysDashDot, sysDashDotDot
    }

    public enum Cap: String, Hashable, Sendable { case flat, rnd, sq }

    public struct Head: Hashable, Sendable {
        public enum Kind: String, Hashable, Sendable { case triangle, stealth, arrow, diamond, oval }

        public let kind: Kind
        /// In widths of the line.
        public let width, length: Double
    }

    public var width: Double
    public var color: SlideColor
    public var dash = Dash.solid
    public var cap = Cap.flat
    public var start: Head?
    public var end: Head?

    public init(width: Double, color: SlideColor) {
        self.width = width
        self.color = color
    }
}

public struct SlideShadow: Equatable, Sendable {
    public let color: SlideColor
    public let blur: Double
    public let offset: CGSize
}

/// Lengths in a file: 12,700 for each point.
enum Length {
    static func read(_ text: String?) -> Double? { text.flatMap { Double($0) }.map { $0 / 12_700 } }
    static func write(_ points: Double) -> String { String(Int((points * 12_700).rounded())) }
}

/// Reads fills and lines of one part, whose pictures have names that only this part knows.
struct LookReader: Sendable {
    let colors: ColorNames
    let relationships: Relationships

    private static let fillNames: Set = [
        "a:noFill", "a:solidFill", "a:gradFill", "a:blipFill", "a:pattFill", "a:grpFill",
    ]

    func with(_ color: SlideColor?) -> LookReader {
        LookReader(colors: colors.with(color), relationships: relationships)
    }

    /// - Parameter group: the fill of the group around it.
    /// - Returns: nil when the element says nothing about it.
    func fill(in parent: XMLElement?, group: SlideFill = .none) -> SlideFill? {
        parent?.elements.first { Self.fillNames.contains($0.name) }.flatMap { fill($0, group: group) }
    }

    func fill(_ xml: XMLElement, group: SlideFill = .none) -> SlideFill? {
        switch xml.name {
        case "a:solidFill": return colors.color(in: xml).map(SlideFill.color)
        case "a:gradFill": return gradient(xml)
        case "a:blipFill", "p:blipFill": return picture(xml).map(SlideFill.picture)
        case "a:pattFill":
            // Fine lines and points in two colors: from far away they look like one color between them.
            let front = colors.color(in: xml.first("a:fgClr")) ?? .black
            return .color(front.mixed(with: colors.color(in: xml.first("a:bgClr")) ?? .white, share: 0.6))
        case "a:grpFill": return group
        default: return SlideFill.none
        }
    }

    private func gradient(_ xml: XMLElement) -> SlideFill? {
        let stops = (xml.first("a:gsLst")?.all("a:gs") ?? []).compactMap { stop in
            colors.color(in: stop).map { SlideFill.Stop(place: Percent.read(stop["pos"]) ?? 0, color: $0) }
        }
        guard stops.count > 1 else { return stops.first.map { .color($0.color) } }
        let sorted = stops.sorted { $0.place < $1.place }
        if let path = xml.first("a:path") {
            let place = Edges(path.first("a:fillToRect"))
            let center = CGPoint(x: (place.left + 1 - place.right) / 2, y: (place.top + 1 - place.bottom) / 2)
            return .gradient(.init(stops: sorted, angle: nil, center: center))
        }
        let angle = (xml.first("a:lin")?["ang"].flatMap { Double($0) } ?? 5_400_000) / 60_000
        return .gradient(.init(stops: sorted, angle: angle, center: CGPoint(x: 0.5, y: 0.5)))
    }

    func picture(_ xml: XMLElement) -> SlideFill.Picture? {
        guard let blip = xml.first("a:blip"), let id = blip["r:embed"], let part = relationships[id]?.part else {
            return nil
        }
        let tile = xml.first("a:tile").map { tile in
            CGSize(width: Percent.read(tile["sx"]) ?? 1, height: Percent.read(tile["sy"]) ?? 1)
        }
        return SlideFill.Picture(
            part: part, crop: Edges(xml.first("a:srcRect")), inset: Edges(xml.at("a:stretch", "a:fillRect")),
            opacity: Percent.read(blip.first("a:alphaModFix")?["amt"]) ?? 1, tile: tile
        )
    }

    /// - Parameter usual: what is not said here, such as the line of the theme.
    /// - Returns: nil when there is no line.
    func line(_ xml: XMLElement?, usual: SlideLine? = nil) -> SlideLine? {
        guard let xml else { return usual }
        if xml.first("a:noFill") != nil { return nil }
        let color: SlideColor? = switch fill(in: xml) {
        case .color(let color): color
        // Lines in several colors are rare.
        case .gradient(let gradient): gradient.stops.first?.color
        default: nil
        }
        guard let color = color ?? usual?.color else { return nil }
        var line = usual ?? SlideLine(width: 0.75, color: color)
        line.color = color
        line.width = Length.read(xml["w"]) ?? line.width
        line.dash = xml.first("a:prstDash")?["val"].flatMap(SlideLine.Dash.init) ?? line.dash
        line.cap = xml["cap"].flatMap(SlideLine.Cap.init) ?? line.cap
        line.start = xml.first("a:headEnd").map(head) ?? line.start
        line.end = xml.first("a:tailEnd").map(head) ?? line.end
        return line
    }

    private func head(_ xml: XMLElement) -> SlideLine.Head? {
        guard let kind = xml["type"].flatMap(SlideLine.Head.Kind.init) else { return nil }
        let sizes = ["sm": 2.0, "med": 3, "lg": 5]
        return SlideLine.Head(kind: kind, width: sizes[xml["w"] ?? "med"] ?? 3, length: sizes[xml["len"] ?? "med"] ?? 3)
    }

    func shadow(_ effects: XMLElement?) -> SlideShadow? {
        guard let shadow = effects?.first("a:outerShdw"), let color = colors.color(in: shadow) else { return nil }
        let distance = Length.read(shadow["dist"]) ?? 0
        let angle = (shadow["dir"].flatMap { Double($0) } ?? 0) / 60_000 * .pi / 180
        return SlideShadow(
            color: color, blur: Length.read(shadow["blurRad"]) ?? 0,
            offset: CGSize(width: cos(angle) * distance, height: sin(angle) * distance)
        )
    }
}
