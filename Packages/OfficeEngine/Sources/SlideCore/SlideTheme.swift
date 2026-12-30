import OOXMLCore

/// The colors, fonts and styles that belong to a master.
struct SlideTheme: Sendable {
    static let colorNames = [
        "dk1", "lt1", "dk2", "lt2", "accent1", "accent2", "accent3", "accent4", "accent5", "accent6", "hlink",
        "folHlink",
    ]
    /// Those of Office.
    private static let usualColors: [UInt32] = [
        0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47,
        0x0563C1, 0x954F72,
    ]

    struct Fonts: Equatable, Sendable {
        /// For Latin and Cyrillic letters, for East Asian ones, and for right-to-left ones.
        var latin = "Calibri", eastAsian = "", complex = ""

        init() {}

        init(_ xml: XMLElement?) {
            latin = xml?.first("a:latin")?["typeface"] ?? latin
            eastAsian = xml?.first("a:ea")?["typeface"] ?? ""
            complex = xml?.first("a:cs")?["typeface"] ?? ""
        }
    }

    let name: String
    let colors: [String: UInt32]
    let major, minor: Fonts
    private let fills, backgrounds, lines, effects: [XMLElement]

    init(_ xml: XMLElement?) {
        name = xml?["name"] ?? ""
        let parts = xml?.first("a:themeElements"), scheme = parts?.first("a:clrScheme")
        var colors = Dictionary(uniqueKeysWithValues: zip(Self.colorNames, Self.usualColors))
        for name in Self.colorNames {
            guard let color = scheme?.first("a:" + name)?.elements.first else { continue }
            if let number = (color["lastClr"] ?? color["val"]).flatMap({ UInt32($0, radix: 16) }) {
                colors[name] = number
            }
        }
        self.colors = colors
        major = Fonts(parts?.at("a:fontScheme", "a:majorFont"))
        minor = Fonts(parts?.at("a:fontScheme", "a:minorFont"))
        let format = parts?.first("a:fmtScheme")
        fills = format?.first("a:fillStyleLst")?.elements ?? []
        backgrounds = format?.first("a:bgFillStyleLst")?.elements ?? []
        lines = format?.first("a:lnStyleLst")?.elements ?? []
        effects = format?.first("a:effectStyleLst")?.elements ?? []
    }

    /// Numbers from 1001 stand for the styles of backgrounds. 0 means nothing.
    func fill(_ index: Int) -> XMLElement? {
        index > 1_000 ? Self.element(index - 1_000, of: backgrounds) : Self.element(index, of: fills)
    }

    func line(_ index: Int) -> XMLElement? { Self.element(index, of: lines) }
    func effect(_ index: Int) -> XMLElement? { Self.element(index, of: effects)?.first("a:effectLst") }

    private static func element(_ index: Int, of list: [XMLElement]) -> XMLElement? {
        index > 0 && !list.isEmpty ? list[min(index, list.count) - 1] : nil
    }

    /// "+mj-lt" is the font of titles, "+mn-lt" the one of everything else.
    func font(_ name: String) -> String {
        guard name.hasPrefix("+") else { return name }
        let fonts = name.hasPrefix("+mj") ? major : minor
        if name.hasSuffix("-ea") { return fonts.eastAsian }
        return name.hasSuffix("-cs") ? fonts.complex : fonts.latin
    }
}
