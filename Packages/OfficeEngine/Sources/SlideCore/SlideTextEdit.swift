import OOXMLCore

/// The text of a shape while somebody writes. Each piece keeps what the file says about it, also what the app does
/// not know.
public struct SlideTextEdit: Hashable, Sendable {
    public struct Run: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case text
            case line
            /// Such as the number of the slide. Its text cannot be changed.
            case field(XMLElement)
        }

        public var text: String
        /// `a:rPr`
        public var properties: XMLElement?
        public var kind = Kind.text

        public init(text: String, properties: XMLElement?, kind: Kind = .text) {
            (self.text, self.properties, self.kind) = (text, properties, kind)
        }

        init?(_ xml: XMLElement) {
            let properties = xml.first("a:rPr")
            switch xml.name {
            case "a:r": self.init(text: xml.first("a:t")?.text ?? "", properties: properties)
            case "a:br": self.init(text: "\n", properties: properties, kind: .line)
            case "a:fld": self.init(text: xml.first("a:t")?.text ?? "", properties: properties, kind: .field(xml))
            default: return nil
            }
        }

        var xml: XMLElement {
            let look = properties.map { [$0] } ?? []
            switch kind {
            case .line: return XMLElement("a:br", [:], look)
            case .field(let field):
                return field.changing("a:rPr", order: ["a:rPr", "a:pPr", "a:t"]) { _ in properties }
            case .text:
                return XMLElement("a:r", [:], look + [XMLElement("a:t", [], text.isEmpty ? [] : [.text(text)])])
            }
        }
    }

    public struct Paragraph: Hashable, Sendable {
        public var runs: [Run]
        /// `a:pPr`
        public var properties: XMLElement?
        /// `a:endParaRPr`: how it goes on after the last letter.
        public var end: XMLElement?

        public init(runs: [Run], properties: XMLElement?, end: XMLElement? = nil) {
            (self.runs, self.properties, self.end) = (runs, properties, end)
        }

        init(_ xml: XMLElement) {
            self.init(
                runs: xml.elements.compactMap(Run.init), properties: xml.first("a:pPr"), end: xml.first("a:endParaRPr")
            )
        }

        var xml: XMLElement {
            let parts = [properties].compactMap(\.self) + runs.map(\.xml) + [end].compactMap(\.self)
            return XMLElement("a:p", [], parts.map(XMLNode.element))
        }
    }

    public var paragraphs: [Paragraph]

    public init(paragraphs: [Paragraph]) { self.paragraphs = paragraphs }

    init(_ body: XMLElement) { paragraphs = body.all("a:p").map(Paragraph.init) }

    /// The same frame and lists, with this text.
    func written(to body: XMLElement) -> XMLElement {
        var copy = body
        copy.children.removeAll { if case .element(let child) = $0 { child.name == "a:p" } else { false } }
        let all = paragraphs.isEmpty ? [Paragraph(runs: [], properties: nil)] : paragraphs
        copy.children += all.map { .element($0.xml) }
        return copy
    }
}

/// What the bars change in letters. Nil means: leave it.
public struct SlideRunChange: Hashable, Sendable {
    public var font: String?
    public var size: Double?
    public var isBold: Bool?
    public var isItalic: Bool?
    public var isUnderlined: Bool?
    public var isStruck: Bool?
    public var color: SlidePaint?
    /// `.none` takes it away.
    public var marker: SlidePaint?

    public init() {}

    private static let order = [
        "a:ln", "a:noFill", "a:solidFill", "a:gradFill", "a:blipFill", "a:pattFill", "a:grpFill", "a:effectLst",
        "a:effectDag", "a:highlight", "a:uLnTx", "a:uLn", "a:uFillTx", "a:uFill", "a:latin", "a:ea", "a:cs", "a:sym",
        "a:hlinkClick", "a:hlinkMouseOver", "a:rtl", "a:extLst",
    ]

    /// - Parameter name: "a:rPr", or "a:endParaRPr" for the end of a paragraph.
    public func applied(to properties: XMLElement?, name: String = "a:rPr") -> XMLElement {
        var xml = properties ?? XMLElement(name)
        if let size { xml["sz"] = String(Int((min(max(size, 1), 4_000) * 100).rounded())) }
        if let isBold { xml["b"] = isBold ? "1" : "0" }
        if let isItalic { xml["i"] = isItalic ? "1" : "0" }
        if let isUnderlined { xml["u"] = isUnderlined ? "sng" : "none" }
        if let isStruck { xml["strike"] = isStruck ? "sngStrike" : "noStrike" }
        if let color { xml = color.fill(xml, order: Self.order) }
        if let marker {
            xml = xml.changing("a:highlight", order: Self.order) { _ in
                marker.color.map { XMLElement("a:highlight", [:], [$0]) }
            }
        }
        if let font {
            // Cyrillic letters use the Latin font as well.
            for name in ["a:latin", "a:cs"] {
                xml = xml.setting(XMLElement(name, ["typeface": font]), order: Self.order)
            }
        }
        return xml
    }
}

/// A color to paint with: a fixed one, or one of the theme that changes with it.
public enum SlidePaint: Hashable, Sendable {
    case none
    case rgb(UInt32)
    /// Such as "accent1". `light` from -1 (black) to 1 (white).
    case theme(String, light: Double)

    var color: XMLElement? {
        switch self {
        case .none: return nil
        case .rgb(let number):
            let text = String(number & 0xFFFFFF, radix: 16, uppercase: true)
            return XMLElement("a:srgbClr", ["val": String(repeating: "0", count: 6 - text.count) + text])
        case .theme(let name, let light):
            var changes: [XMLElement] = []
            if light != 0 { changes.append(XMLElement("a:lumMod", ["val": Percent.write(1 - abs(light))])) }
            if light > 0 { changes.append(XMLElement("a:lumOff", ["val": Percent.write(light)])) }
            return XMLElement("a:schemeClr", ["val": name], changes)
        }
    }

    static let fills = ["a:noFill", "a:solidFill", "a:gradFill", "a:blipFill", "a:pattFill", "a:grpFill"]

    /// The same element with this fill instead of its own.
    func fill(_ xml: XMLElement, order: [String]) -> XMLElement {
        let empty = Self.fills.reduce(xml) { $0.removing($1) }
        let fill = color.map { XMLElement("a:solidFill", [:], [$0]) } ?? XMLElement("a:noFill")
        return empty.setting(fill, order: order)
    }
}

/// What the bars change in paragraphs.
public struct SlideParagraphChange: Hashable, Sendable {
    public enum List: Hashable, Sendable { case none, bullets, numbers }

    public var alignment: SlideParagraph.Alignment?
    public var list: List?
    /// One step in or out.
    public var levels = 0
    /// 1 is a single line.
    public var lineSpacing: Double?

    public init() {}

    private static let order = [
        "a:lnSpc", "a:spcBef", "a:spcAft", "a:buClrTx", "a:buClr", "a:buSzTx", "a:buSzPct", "a:buSzPts", "a:buFontTx",
        "a:buFont", "a:buNone", "a:buAutoNum", "a:buChar", "a:buBlip", "a:tabLst", "a:defRPr", "a:extLst",
    ]

    public func applied(to properties: XMLElement?) -> XMLElement {
        var xml = properties ?? XMLElement("a:pPr")
        if let alignment { xml["algn"] = alignment.rawValue }
        if levels != 0 {
            let level = min(max((xml["lvl"].flatMap { Int($0) } ?? 0) + levels, 0), 8)
            xml["lvl"] = level == 0 ? nil : String(level)
            // The level brings its own place.
            if list == nil { (xml["marL"], xml["indent"]) = (nil, nil) }
        }
        if let lineSpacing {
            let share = XMLElement("a:spcPct", ["val": Percent.write(lineSpacing)])
            xml = xml.setting(XMLElement("a:lnSpc", [:], [share]), order: Self.order)
        }
        return list.map { apply($0, to: xml) } ?? xml
    }

    private func apply(_ list: List, to properties: XMLElement) -> XMLElement {
        let old = ["a:buNone", "a:buAutoNum", "a:buChar", "a:buBlip", "a:buFont", "a:buFontTx"]
        var xml = old.reduce(properties) { $0.removing($1) }
        guard list != .none else {
            (xml["marL"], xml["indent"]) = ("0", "0")
            return xml.setting(XMLElement("a:buNone"), order: Self.order)
        }
        let step = 342_900, level = xml["lvl"].flatMap { Int($0) } ?? 0
        (xml["marL"], xml["indent"]) = (String(step + level * 457_200), String(-step))
        xml = xml.setting(XMLElement("a:buFont", ["typeface": "Arial"]), order: Self.order)
        let sign = list == .numbers ? XMLElement("a:buAutoNum", ["type": "arabicPeriod"])
            : XMLElement("a:buChar", ["char": "•"])
        return xml.setting(sign, order: Self.order)
    }
}
