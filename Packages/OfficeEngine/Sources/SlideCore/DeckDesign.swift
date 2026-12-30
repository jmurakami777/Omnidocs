import Foundation
import OOXMLCore

/// Backgrounds and themes.
extension Deck {
    public enum Background: Hashable, Sendable {
        /// As the layout wants it.
        case layout
        case paint(SlidePaint)
        case picture(Data, fileExtension: String)
    }

    /// - Parameter slide: nil for all slides: then the masters change, and no slide has one of its own.
    public mutating func setBackground(_ background: Background, of slide: Int?) throws(OfficeError) {
        guard let slide else { return try setBackgroundOfAll(background) }
        guard let index = index(of: slide) else { return }
        var link: String?
        if case .picture(let data, let ending) = background {
            link = slides[index].relationships.add("image", to: addMedia(data, ending))
        }
        slides[index].xml = Self.with(background, link, slides[index].xml)
    }

    private mutating func setBackgroundOfAll(_ background: Background) throws(OfficeError) {
        var media: PartName?
        if case .picture(let data, let ending) = background { media = addMedia(data, ending) }
        for index in slides.indices { slides[index].xml = Self.with(.layout, nil, slides[index].xml) }
        guard background != .layout else { return }
        for (part, context) in contexts where context.below == nil {
            var links = context.relationships
            let link = media.map { links.add("image", to: $0) }
            package.set(Self.with(background, link, context.root), for: part)
            package.set(links, of: part)
        }
        try readContexts()
    }

    private static func with(_ background: Background, _ link: String?, _ xml: XMLElement) -> XMLElement {
        xml.changing("p:cSld") { page in
            page.changing("p:bg", order: ["p:bg", "p:spTree", "p:custDataLst", "p:controls", "p:extLst"]) { _ in
                let empty = XMLElement("p:bgPr", [:], [XMLElement("a:effectLst")])
                let order = SlidePaint.fills + ["a:effectLst", "a:effectDag", "a:extLst"]
                switch background {
                case .layout, .paint(.none): return nil
                case .paint(let paint): return XMLElement("p:bg", [:], [paint.fill(empty, order: order)])
                case .picture:
                    guard let link else { return nil }
                    let fill = XMLElement("a:blipFill", ["dpi": "0", "rotWithShape": "1"], [
                        XMLElement("a:blip", ["r:embed": link]),
                        XMLElement("a:stretch", [:], [XMLElement("a:fillRect")]),
                    ])
                    return XMLElement("p:bg", [:], [empty.setting(fill, order: order)])
                }
            }
        }
    }

    // MARK: Themes

    /// Colors and fonts for a whole presentation.
    public struct Design: Identifiable, Hashable, Sendable {
        public let id: String
        /// In the order of `SlideTheme`: two dark and two light ones in pairs, six accents, two for links.
        public let colors: [UInt32]
        /// For titles, and for everything else.
        public let titleFont: String
        public let textFont: String

        public init(id: String, colors: [UInt32], titleFont: String, textFont: String) {
            (self.id, self.colors, self.titleFont, self.textFont) = (id, colors, titleFont, textFont)
        }
    }

    /// Of the slide, or of the first master.
    public func design(of slide: Int?) -> Design? {
        let own = slide.flatMap(layout).flatMap { contexts[$0] }
        guard let theme = (own ?? layoutParts.first.flatMap { contexts[$0] })?.theme else { return nil }
        return Design(
            id: theme.name, colors: SlideTheme.colorNames.map { theme.colors[$0] ?? 0 }, titleFont: theme.major.latin,
            textFont: theme.minor.latin
        )
    }

    /// What a color of the theme looks like on a slide, for the choice of colors.
    public func color(_ paint: SlidePaint, on slide: Int) -> SlideColor? {
        guard let index = index(of: slide), let color = paint.color else { return nil }
        return context(of: slides[index]).colors.color(color)
    }

    /// Changes colors and fonts of all masters. What has a color of its own keeps it.
    public mutating func setDesign(_ design: Design) throws(OfficeError) {
        guard design.colors.count == SlideTheme.colorNames.count else { return }
        let masters = contexts.values.filter { $0.below == nil }
        for part in Set(masters.compactMap { $0.relationships.first("theme")?.part }) {
            guard let theme = try package.xml(of: part) else { continue }
            package.set(ThemeWriter.write(design, to: theme), for: part)
        }
        try readContexts()
    }
}

enum ThemeWriter {
    static func write(_ design: Deck.Design, to theme: XMLElement) -> XMLElement {
        var theme = theme
        theme["name"] = design.id
        return theme.changing("a:themeElements") { parts in
            let order = ["a:clrScheme", "a:fontScheme", "a:fmtScheme", "a:extLst"]
            return parts.setting(colors(design), order: order).changing("a:fontScheme", order: order) { fonts in
                var fonts = fonts
                fonts["name"] = design.id
                let names = ["a:majorFont", "a:minorFont", "a:extLst"]
                return fonts.changing("a:majorFont", order: names) { font($0, design.titleFont) }
                    .changing("a:minorFont", order: names) { font($0, design.textFont) }
            }
        }
    }

    static func colors(_ design: Deck.Design) -> XMLElement {
        let colors = zip(SlideTheme.colorNames, design.colors).map { name, color in
            XMLElement("a:" + name, [:], [SlidePaint.rgb(color).color].compactMap(\.self))
        }
        return XMLElement("a:clrScheme", ["name": design.id], colors)
    }

    private static func font(_ xml: XMLElement, _ name: String) -> XMLElement {
        let order = ["a:latin", "a:ea", "a:cs", "a:font", "a:extLst"]
        let new = xml.setting(XMLElement("a:latin", ["typeface": name]), order: order)
        return ["a:ea", "a:cs"].reduce(new) { xml, name in
            xml.first(name) == nil ? xml.setting(XMLElement(name, ["typeface": ""]), order: order) : xml
        }
    }
}
