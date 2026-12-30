import OOXMLCore

/// The look of text (`w:rPr`) in both directions.
extension WordTextStyle {
    /// Office fixes the order of these elements.
    static let order = [
        "w:rStyle", "w:rFonts", "w:b", "w:bCs", "w:i", "w:iCs", "w:caps", "w:smallCaps", "w:strike", "w:dstrike",
        "w:outline", "w:shadow", "w:emboss", "w:imprint", "w:noProof", "w:snapToGrid", "w:vanish", "w:webHidden",
        "w:color", "w:spacing", "w:w", "w:kern", "w:position", "w:sz", "w:szCs", "w:highlight", "w:u", "w:effect",
        "w:bdr", "w:shd", "w:fitText", "w:vertAlign", "w:rtl", "w:cs", "w:em", "w:lang", "w:eastAsianLayout",
        "w:specVanish", "w:oMath",
    ]

    /// Reads what the editor can change.
    /// - Parameter fonts: the fonts of the theme, because many files only name "the font for headings".
    init(_ properties: XMLElement?, fonts: ThemeFonts) {
        self.init()
        guard let properties else { return }
        isBold = properties.flag("w:b", attribute: "w:val")
        isItalic = properties.flag("w:i", attribute: "w:val")
        isStruck = properties.flag("w:strike", attribute: "w:val")
        underline = properties.first("w:u")?["w:val"]
        position = properties.first("w:vertAlign")?["w:val"]
        color = properties.first("w:color")?["w:val"].map { $0 == "auto" ? $0 : $0.uppercased() }
        highlight = Self.highlight(in: properties)
        // Without a unit these are half points.
        let size = properties.first("w:sz")?["w:val"]
        self.size = size.flatMap(Double.init).map { $0 / 2 } ?? WordLength.points(size)
        font = properties.first("w:rFonts").flatMap(fonts.name)
    }

    private static func highlight(in properties: XMLElement) -> String? {
        if let name = properties.first("w:highlight")?["w:val"] { return name }
        guard let fill = properties.first("w:shd")?["w:fill"], fill != "auto" else { return nil }
        return "#" + fill.uppercased()
    }

    /// Whether these properties say more than the editor can show.
    static func isPlain(_ properties: XMLElement, fonts: ThemeFonts) -> Bool {
        let style = WordTextStyle(properties, fonts: fonts)
        return style.applied(to: nil, fonts: fonts) == properties
    }

    /// Changes only what is different from the original.
    func applied(to original: XMLElement?, fonts: ThemeFonts) -> XMLElement {
        let old = WordTextStyle(original, fonts: fonts)
        var new = original ?? XMLElement("w:rPr")
        func set(_ name: String, _ attributes: KeyValuePairs<String, String?>?) {
            new = attributes.map { new.setting(XMLElement(name, $0), order: Self.order) } ?? new.removing(name)
        }
        func set(_ names: [String], flag: Bool?) {
            for name in names { set(name, flag.map { ["w:val": $0 ? nil : "0"] }) }
        }
        if font != old.font { new = Self.setting(font: font, in: new) }
        // Hebrew and Arabic have properties of their own. They follow only when they are there.
        if isBold != old.isBold { set(["w:b"] + (new.first("w:bCs") == nil ? [] : ["w:bCs"]), flag: isBold) }
        if isItalic != old.isItalic { set(["w:i"] + (new.first("w:iCs") == nil ? [] : ["w:iCs"]), flag: isItalic) }
        if isStruck != old.isStruck { set(["w:strike"], flag: isStruck) }
        if color != old.color { set("w:color", color.map { ["w:val": $0] }) }
        if size != old.size {
            let value = size.map { String(Int(($0 * 2).rounded())) }
            set("w:sz", value.map { ["w:val": $0] })
            if value == nil || new.first("w:szCs") != nil { set("w:szCs", value.map { ["w:val": $0] }) }
        }
        if highlight != old.highlight {
            let isName = highlight?.hasPrefix("#") == false
            set("w:highlight", isName ? highlight.map { ["w:val": $0] } : nil)
            set("w:shd", isName ? nil : highlight.map {
                ["w:val": "clear", "w:color": "auto", "w:fill": String($0.dropFirst())]
            })
        }
        if underline != old.underline { set("w:u", underline.map { ["w:val": $0] }) }
        if position != old.position { set("w:vertAlign", position.map { ["w:val": $0] }) }
        return new
    }

    private static func setting(font: String?, in properties: XMLElement) -> XMLElement {
        guard let font else { return properties.removing("w:rFonts") }
        // A Latin font has no Korean letters. Word then takes the font for them from the style.
        let names = ["w:ascii", "w:hAnsi", "w:cs"] + (ThemeFonts.isEastAsian(font) ? ["w:eastAsia"] : [])
        return properties.setting(XMLElement("w:rFonts", names.map { XMLAttribute($0, font) }), order: order)
    }
}

/// The two fonts of a design: one for headings, one for everything else.
struct ThemeFonts: Equatable, Sendable {
    var major: String?
    var minor: String?

    init(major: String? = nil, minor: String? = nil) {
        self.major = major
        self.minor = minor
    }

    init(_ theme: XMLElement?) {
        let fonts = theme?.at("a:themeElements", "a:fontScheme")
        major = fonts?.at("a:majorFont", "a:latin")?["typeface"].flatMap { $0.isEmpty ? nil : $0 }
        minor = fonts?.at("a:minorFont", "a:latin")?["typeface"].flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The font in `w:rFonts`.
    func name(_ fonts: XMLElement) -> String? {
        if let theme = fonts["w:asciiTheme"] ?? fonts["w:hAnsiTheme"] {
            return theme.hasPrefix("major") ? major : minor
        }
        if fonts["w:hint"] == "eastAsia", let name = fonts["w:eastAsia"] { return name }
        return fonts["w:ascii"] ?? fonts["w:hAnsi"]
    }

    static func isEastAsian(_ font: String) -> Bool {
        let signs = [
            "gothic", "batang", "gulim", "dotum", "myungjo", "myeongjo", "malgun", "nanum", "mincho", "meiryo",
            "simsun", "simhei", "kaiti", "fangsong", "song", "yahei", "pingfang", "hiragino", "sd neo", "cjk", "고딕",
            "명조", "바탕", "돋움", "굴림",
        ]
        let name = font.lowercased()
        return signs.contains { name.contains($0) } && !name.contains("century") && !name.contains("franklin")
    }
}
