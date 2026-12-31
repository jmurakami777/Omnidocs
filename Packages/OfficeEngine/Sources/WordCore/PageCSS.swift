import Foundation
import OOXMLCore

/// Rules for the look of something on the editor page. Later rules replace earlier ones.
///
/// Everything here comes from a file that somebody else can have made. So names are checked letter by letter, and
/// numbers are written by us.
struct PageCSS: Equatable, Sendable {
    private var names: [String] = []
    private var values: [String: String] = [:]

    subscript(name: String) -> String? {
        get { values[name] }
        set {
            if values[name] == nil, newValue != nil { names.append(name) }
            if newValue == nil { names.removeAll { $0 == name } }
            values[name] = newValue
        }
    }

    /// Nil when there is nothing to say.
    var text: String? {
        names.isEmpty ? nil : names.compactMap { name in values[name].map { "\(name):\($0)" } }.joined(separator: ";")
    }

    static func number(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        return rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
    }

    static func points(_ value: Double) -> String { number(min(max(value, -2000), 2000)) + "pt" }

    /// Nil for "auto" and for everything that is not a color.
    static func color(_ value: String?) -> String? {
        guard let value, value.count == 6, value.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + value
    }

    // MARK: Text

    mutating func add(text properties: XMLElement?, fonts: ThemeFonts) {
        guard let properties else { return }
        let style = WordTextStyle(properties, fonts: fonts)
        if let font = style.font { self["font-family"] = Self.family(font) }
        if let size = style.size { self["font-size"] = Self.points(size) }
        if let isBold = style.isBold { self["font-weight"] = isBold ? "bold" : "normal" }
        if let isItalic = style.isItalic { self["font-style"] = isItalic ? "italic" : "normal" }
        if let color = style.color { self["color"] = Self.color(color) ?? "inherit" }
        if let highlight = style.highlight { self["background-color"] = Self.background(highlight) }
        switch style.position {
        case "superscript": self["vertical-align"] = "super"
        case "subscript": self["vertical-align"] = "sub"
        default: break
        }
        addLines(style, isDouble: properties.flag("w:dstrike", attribute: "w:val") == true)
        if let isCapital = properties.flag("w:caps", attribute: "w:val") {
            self["text-transform"] = isCapital ? "uppercase" : "none"
        }
        if let isSmall = properties.flag("w:smallCaps", attribute: "w:val") {
            self["font-variant-caps"] = isSmall ? "small-caps" : "normal"
        }
        if let space = WordLength.points(properties.first("w:spacing")?["w:val"]) {
            self["letter-spacing"] = Self.points(space)
        }
        // Hidden text can be seen here. Otherwise somebody deletes it without knowing.
        if properties.flag("w:vanish", attribute: "w:val") == true { self["opacity"] = "0.5" }
    }

    private mutating func addLines(_ style: WordTextStyle, isDouble: Bool) {
        guard style.underline != nil || style.isStruck != nil || isDouble else { return }
        var lines = Set((self["text-decoration-line"] ?? "").split(separator: " ").map(String.init))
        if let underline = style.underline { lines = Self.changing(lines, "underline", isOn: underline != "none") }
        if style.isStruck != nil || isDouble {
            lines = Self.changing(lines, "line-through", isOn: style.isStruck == true || isDouble)
        }
        self["text-decoration-line"] = lines.isEmpty ? "none" : lines.sorted().joined(separator: " ")
    }

    private static func changing(_ lines: Set<String>, _ line: String, isOn: Bool) -> Set<String> {
        isOn ? lines.union([line]) : lines.subtracting([line])
    }

    static func family(_ font: String) -> String {
        let name = String(font.filter { $0.isLetter || $0.isNumber || " -_.".contains($0) })
        let lowercased = name.lowercased()
        func isOne(of signs: [String]) -> Bool { signs.contains { lowercased.contains($0) } }
        // Not every font of Office exists on an iPhone. Then the next one of the same kind is used.
        let kind = if isOne(of: ["courier", "consolas", "mono"]) {
            "monospace"
        } else if isOne(of: [
            "times", "cambria", "georgia", "garamond", "book", "palatino", "serif", "batang", "myungjo", "myeongjo",
            "mincho", "song", "바탕", "명조", "roman", "didot",
        ]) && !isOne(of: ["sans"]) {
            "\"Times New Roman\",serif"
        } else {
            "\"Helvetica Neue\",sans-serif"
        }
        return name.isEmpty ? kind : "\"\(name)\",\(kind)"
    }

    /// Word has fifteen colors for its marker. Everything else is a number.
    static func background(_ highlight: String) -> String {
        let name = highlight.hasPrefix("#") ? String(highlight.dropFirst()) : highlights[highlight]
        return color(name) ?? "transparent"
    }

    static let highlights = [
        "yellow": "FFFF00", "green": "00FF00", "cyan": "00FFFF", "magenta": "FF00FF", "blue": "0000FF",
        "red": "FF0000", "darkBlue": "000080", "darkCyan": "008080", "darkGreen": "008000", "darkMagenta": "800080",
        "darkRed": "800000", "darkYellow": "808000", "darkGray": "808080", "lightGray": "C0C0C0", "black": "000000",
        "white": "FFFFFF",
    ]

    // MARK: Paragraphs

    /// - Parameter isDefault: these are the values for the whole file. Then a table may have others.
    mutating func add(paragraph properties: XMLElement?, isDefault: Bool = false) {
        guard let properties else { return }
        let layout = WordLayout(properties)
        if let alignment = layout.alignment { self["text-align"] = alignment.rawValue }
        if let before = layout.before { self["margin-top"] = Self.points(before) }
        if let after = layout.after {
            self["margin-bottom"] = isDefault ? "var(--after,\(Self.points(after)))" : Self.points(after)
        }
        if let line = layout.lineHeight {
            self["line-height"] = isDefault ? "var(--line,\(Self.height(line)))" : Self.height(line)
        }
        if let indent = layout.indent { self["margin-left"] = Self.points(indent) }
        if let first = layout.firstLine { self["text-indent"] = Self.points(first) }
        addRest(paragraph: properties)
    }

    /// What the editor page does not know from the paragraph itself.
    mutating func addRest(paragraph properties: XMLElement) {
        if let spacing = properties.first("w:spacing"), let line = WordLength.points(spacing["w:line"]) {
            switch spacing["w:lineRule"] {
            case "exact": self["line-height"] = Self.points(line)
            case "atLeast": self["line-height"] = "max(\(Self.points(line)),1.17em)"
            default: break
            }
        }
        if let right = WordLength.points(properties.first("w:ind").flatMap { $0["w:right"] ?? $0["w:end"] }) {
            self["margin-right"] = Self.points(right)
        }
        if let fill = Self.color(properties.first("w:shd")?["w:fill"]) { self["background-color"] = fill }
        for side in ["top", "bottom", "left", "right"] {
            guard let border = properties.first("w:pBdr")?.first("w:" + side) else { continue }
            self["border-" + side] = Self.border(border)
        }
        if properties.flag("w:bidi", attribute: "w:val") == true { self["direction"] = "rtl" }
    }

    /// Word measures from line to line of the font, a page from the size of the letters.
    static func height(_ lines: Double) -> String { number(min(max(lines, 0.1), 20) * 1.17) }

    /// The width is written in eighths of a point.
    static func border(_ border: XMLElement) -> String {
        guard let kind = border["w:val"], kind != "nil", kind != "none" else { return "none" }
        let width = min(max((border.decimal("w:sz") ?? 4) / 8, 0.5), 12)
        let line = switch kind {
        case "dotted": "dotted"
        case "dashed", "dashSmallGap", "dotDash", "dotDotDash": "dashed"
        case "double", "triple": "double"
        default: "solid"
        }
        let color = color(border["w:color"]) ?? "#000000"
        let size = "\(number(kind == "double" ? max(width, 2) : width))pt"
        // WebKit loses very thin lines between cells. The page knows how thin they can be on its screen.
        return "\(width < 3 ? "max(\(size), var(--hair, 0px))" : size) \(line) \(color)"
    }
}
