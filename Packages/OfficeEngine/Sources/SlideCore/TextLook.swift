import Foundation
import OOXMLCore

/// Collects the look of a paragraph from all places where it is described: file, master, layout, shape, paragraph.
struct TextLook {
    private enum BulletKind { case none, text(String), number(String) }

    var paragraph = SlideParagraph()
    var run = SlideRunLook()
    private var bullet = BulletKind.none
    private(set) var firstNumber = 1
    private var bulletFont: String?
    private var bulletColor: SlideColor?
    /// Part of the size of the text, or points.
    private var bulletSize = SlideParagraph.Spacing.share(1)
    let theme: SlideTheme

    init(theme: SlideTheme) {
        self.theme = theme
        run.font = theme.minor.latin
        run.eastAsianFont = theme.minor.eastAsian
    }

    /// - Parameter xml: `a:pPr` or one of the levels, such as `a:lvl1pPr`.
    mutating func apply(paragraph xml: XMLElement?, _ reader: LookReader) {
        guard let xml else { return }
        if let side = xml["algn"] {
            paragraph.alignment = .init(rawValue: side) ?? (side == "dist" ? .justified : .left)
        }
        paragraph.margin = Length.read(xml["marL"]) ?? paragraph.margin
        paragraph.indent = Length.read(xml["indent"]) ?? paragraph.indent
        paragraph.lineSpacing = Self.spacing(xml.first("a:lnSpc")) ?? paragraph.lineSpacing
        paragraph.before = Self.spacing(xml.first("a:spcBef")) ?? paragraph.before
        paragraph.after = Self.spacing(xml.first("a:spcAft")) ?? paragraph.after
        for part in xml.elements { applyBullet(part, reader) }
        apply(run: xml.first("a:defRPr"), reader)
    }

    private static func spacing(_ xml: XMLElement?) -> SlideParagraph.Spacing? {
        if let share = Percent.read(xml?.first("a:spcPct")?["val"]) { return .share(share) }
        return xml?.first("a:spcPts")?["val"].flatMap { Double($0) }.map { .points($0 / 100) }
    }

    private mutating func applyBullet(_ xml: XMLElement, _ reader: LookReader) {
        switch xml.name {
        case "a:buNone": bullet = .none
        case "a:buChar": bullet = .text(xml["char"] ?? "•")
        // A small picture.
        case "a:buBlip": bullet = .text("•")
        case "a:buAutoNum":
            bullet = .number(xml["type"] ?? "arabicPeriod")
            firstNumber = xml["startAt"].flatMap { Int($0) } ?? 1
        case "a:buFont": bulletFont = xml["typeface"].map(theme.font)
        case "a:buFontTx": bulletFont = nil
        case "a:buClr": bulletColor = reader.colors.color(in: xml)
        case "a:buClrTx": bulletColor = nil
        case "a:buSzPct": bulletSize = .share(Percent.read(xml["val"]) ?? 1)
        case "a:buSzPts": bulletSize = xml["val"].flatMap { Double($0) }.map { .points($0 / 100) } ?? bulletSize
        case "a:buSzTx": bulletSize = .share(1)
        default: break
        }
    }

    var numberKind: String? { if case .number(let kind) = bullet { kind } else { nil } }

    /// - Parameters:
    ///   - first: the look of the first letters, which the bullet follows.
    ///   - number: for a list with numbers.
    func bullet(first: SlideRunLook, number: Int) -> SlideParagraph.Bullet? {
        var look = first
        (look.isUnderlined, look.isStruck, look.baseline, look.link, look.marker) = (false, false, 0, nil, nil)
        if let bulletColor { look.color = bulletColor }
        switch bulletSize {
        case .share(let share): look.size *= share
        case .points(let points): look.size = points
        }
        switch bullet {
        case .none: return nil
        case .number(let kind):
            if let bulletFont { look.font = bulletFont }
            return .init(text: ListNumber.text(number, kind), look: look)
        case .text(let text):
            guard let bulletFont else { return .init(text: text, look: look) }
            if let known = SymbolFont.replacement(text, font: bulletFont) { return .init(text: known, look: look) }
            look.font = bulletFont
            return .init(text: text, look: look)
        }
    }

    // MARK: Letters

    mutating func apply(run xml: XMLElement?, _ reader: LookReader) { Self.apply(xml, to: &run, theme, reader) }

    /// - Parameter xml: `a:rPr` or `a:defRPr`.
    static func apply(_ xml: XMLElement?, to run: inout SlideRunLook, _ theme: SlideTheme, _ reader: LookReader) {
        guard let xml else { return }
        func flag(_ name: String) -> Bool? { xml[name].map { ["1", "true"].contains($0) } }
        run.size = xml["sz"].flatMap { Double($0) }.map { $0 / 100 } ?? run.size
        run.isBold = flag("b") ?? run.isBold
        run.isItalic = flag("i") ?? run.isItalic
        run.isUnderlined = xml["u"].map { $0 != "none" } ?? run.isUnderlined
        run.isStruck = xml["strike"].map { $0 != "noStrike" } ?? run.isStruck
        run.baseline = Percent.read(xml["baseline"]) ?? run.baseline
        run.spacing = xml["spc"].flatMap { Double($0) }.map { $0 / 100 } ?? run.spacing
        run.capitals = xml["cap"].flatMap(SlideRunLook.Capitals.init) ?? run.capitals
        switch reader.fill(in: xml) {
        case .color(let color): run.color = color
        case .gradient(let gradient): run.color = gradient.stops[0].color
        default: break
        }
        run.marker = reader.colors.color(in: xml.first("a:highlight")) ?? run.marker
        if let font = xml.first("a:latin")?["typeface"] { run.font = theme.font(font) }
        if let font = xml.first("a:ea")?["typeface"] { run.eastAsianFont = theme.font(font) }
        guard let link = xml.first("a:hlinkClick") else { return }
        run.link = link["r:id"].flatMap { reader.relationships[$0] }.flatMap { $0.isExternal ? $0.target : nil }
        // Links always have the color of the theme, whatever the text says.
        run.color = reader.colors.color(XMLElement("a:schemeClr", ["val": "hlink"])) ?? run.color
        run.isUnderlined = true
    }
}

/// "1.", "a)", "IV." and so on.
enum ListNumber {
    static func text(_ number: Int, _ kind: String) -> String {
        let start: String = if kind.hasPrefix("alphaLc") {
            letters(number).lowercased()
        } else if kind.hasPrefix("alphaUc") {
            letters(number)
        } else if kind.hasPrefix("romanLc") {
            roman(number).lowercased()
        } else if kind.hasPrefix("romanUc") {
            roman(number)
        } else {
            String(number)
        }
        if kind.hasSuffix("ParenBoth") { return "(\(start))" }
        if kind.hasSuffix("ParenR") { return start + ")" }
        return kind.hasSuffix("Plain") ? start : start + "."
    }

    /// 27 is "AA", 28 is "BB".
    private static func letters(_ number: Int) -> String {
        let number = max(number, 1) - 1
        let letter = Character(UnicodeScalar(UInt8(65 + number % 26)))
        return String(repeating: letter, count: min(number / 26 + 1, 20))
    }

    private static func roman(_ number: Int) -> String {
        let signs = [
            (1_000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"),
            (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I"),
        ]
        var rest = min(max(number, 1), 3_999), text = ""
        for (value, sign) in signs {
            while rest >= value {
                text += sign
                rest -= value
            }
        }
        return text
    }
}

/// Fonts that show little pictures instead of letters. The phone does not have them.
enum SymbolFont {
    private static let wingdings: [UInt32: String] = [
        0x6C: "●", 0x6E: "■", 0x6F: "□", 0x70: "□", 0x71: "❑", 0x72: "❒", 0x73: "⬧", 0x74: "⧫", 0x75: "◆", 0x76: "❖",
        0x77: "⬥", 0xA7: "▪", 0xA8: "◻", 0x9E: "·", 0x9F: "•", 0xA1: "○", 0xD8: "➢", 0xDC: "➲", 0xE0: "→",
        0xE8: "➔", 0xF0: "⇨", 0xFB: "✗", 0xFC: "✓", 0xFD: "☒", 0xFE: "☑", 0x4A: "☺", 0x46: "☞", 0x21: "✏",
    ]
    private static let symbol: [UInt32: String] = [0xB7: "•", 0xA8: "♦", 0xAE: "→", 0xDE: "⇒", 0x2D: "−", 0x6F: "ο"]

    /// Nil: the font has ordinary letters.
    static func replacement(_ text: String, font: String) -> String? {
        let name = font.lowercased()
        let signs = name == "wingdings" ? wingdings : name == "symbol" ? symbol : [:]
        if signs.isEmpty { return name.hasPrefix("wingdings") || name == "webdings" ? "•" : nil }
        // Office also writes such signs into a private part of Unicode.
        let codes = text.unicodeScalars.map { $0.value & 0xFF00 == 0xF000 ? $0.value & 0xFF : $0.value }
        return codes.map { signs[$0] ?? "•" }.joined()
    }
}
