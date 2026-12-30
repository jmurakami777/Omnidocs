import OOXMLCore

/// The styles of a file, such as "Heading 1".
struct WordStyles: Sendable {
    struct Style: Sendable {
        let id: String
        /// The same in all languages, such as "heading 1". The id is not: Word writes "1" or "Titre1".
        let name: String
        /// "paragraph", "character", "table" or "numbering".
        let kind: String
        let parent: String?
        let isDefault: Bool
        let isHidden: Bool
        let element: XMLElement
        /// Not in the file yet. It gets there when it is used.
        let isNew: Bool
    }

    private(set) var all: [Style] = []
    private var numbers: [String: Int] = [:]
    let fonts: ThemeFonts
    private let text: XMLElement?
    private let paragraph: XMLElement?

    init(_ xml: XMLElement?, theme: XMLElement?) {
        fonts = ThemeFonts(theme)
        text = xml?.at("w:docDefaults", "w:rPrDefault", "w:rPr")
        paragraph = xml?.at("w:docDefaults", "w:pPrDefault", "w:pPr")
        for element in xml?.all("w:style") ?? [] { add(element) }
        addMissing()
    }

    /// The first one with an id counts.
    private mutating func add(_ element: XMLElement, isNew: Bool = false) {
        guard let id = element["w:styleId"], numbers[id] == nil else { return }
        numbers[id] = all.count
        all.append(Style(
            id: id, name: element.first("w:name")?["w:val"] ?? id, kind: element["w:type"] ?? "paragraph",
            parent: element.first("w:basedOn")?["w:val"], isDefault: ["1", "true", "on"].contains(element["w:default"]),
            isHidden: element.flag("w:semiHidden", attribute: "w:val") == true, element: element, isNew: isNew
        ))
    }

    /// Headings that everybody can use, also in a file that has none.
    private mutating func addMissing() {
        let base = standard("paragraph")?.id
        for (name, id, element) in WordTemplates.styles(basedOn: base) where named(name) == nil {
            var free = id
            while numbers[free] != nil { free += "x" }
            var element = element
            element["w:styleId"] = free
            add(element, isNew: true)
        }
    }

    subscript(id: String?) -> Style? { id.flatMap { numbers[$0] }.map { all[$0] } }

    func named(_ name: String, kind: String = "paragraph") -> Style? {
        all.first { $0.kind == kind && $0.name.lowercased() == name }
    }

    func standard(_ kind: String) -> Style? { all.first { $0.kind == kind && $0.isDefault } }

    /// From the oldest one to the style itself. A file can lie about who is based on whom.
    private func family(of id: String?, _ kind: String) -> [Style] {
        var family: [Style] = [], next = self[id] ?? standard(kind)
        while let style = next, style.kind == kind, family.count < 32, !family.contains(where: { $0.id == style.id }) {
            family.append(style)
            next = self[style.parent]
        }
        return family.reversed()
    }

    // MARK: Look

    func css(ofParagraph id: String?) -> PageCSS {
        var css = PageCSS()
        css.add(text: text, fonts: fonts)
        css.add(paragraph: paragraph, isDefault: true)
        for style in family(of: id, "paragraph") {
            css.add(text: style.element.first("w:rPr"), fonts: fonts)
            css.add(paragraph: style.element.first("w:pPr"))
        }
        return css
    }

    /// What the paragraph says itself and the editor page cannot show by its own means.
    func css(ofDirect properties: XMLElement?) -> String? {
        guard let properties else { return nil }
        var css = PageCSS()
        css.addRest(paragraph: properties)
        return css.text
    }

    /// Text with its own style, such as "Strong".
    func css(ofText properties: XMLElement) -> PageCSS {
        var css = PageCSS()
        if let id = properties.first("w:rStyle")?["w:val"], self[id]?.kind == "character" {
            family(of: id, "character").forEach { css.add(text: $0.element.first("w:rPr"), fonts: fonts) }
        }
        css.add(text: properties, fonts: fonts)
        return css
    }

    /// The values that a paragraph has without saying so. For the buttons of the editor.
    func layout(ofParagraph id: String?) -> WordLayout {
        let all = [paragraph] + family(of: id, "paragraph").map { $0.element.first("w:pPr") }
        return all.reduce(WordLayout()) { $0.replaced(by: WordLayout($1)) }
    }

    func look(ofText id: String?) -> WordTextStyle {
        let all = [text] + family(of: id, "paragraph").map { $0.element.first("w:rPr") }
        return all.reduce(WordTextStyle()) { $0.replaced(by: WordTextStyle($1, fonts: fonts)) }
    }

    /// The values of text that can have a style of its own, such as "Strong".
    func look(of properties: XMLElement) -> WordTextStyle {
        let name = properties.first("w:rStyle")?["w:val"], isKnown = self[name]?.kind == "character"
        let styles = isKnown ? family(of: name, "character") : []
        let all = styles.map { $0.element.first("w:rPr") } + [properties]
        return all.reduce(WordTextStyle()) { $0.replaced(by: WordTextStyle($1, fonts: fonts)) }
    }

    func look(ofTable properties: XMLElement?) -> TableLook {
        let styles = family(of: properties?.first("w:tblStyle")?["w:val"], "table").map(\.element)
        return TableLook(properties, styles: styles, fonts: fonts)
    }
}

extension WordLayout {
    fileprivate func replaced(by other: WordLayout) -> WordLayout {
        var new = self
        new.style = other.style ?? style
        new.alignment = other.alignment ?? alignment
        new.lineHeight = other.lineHeight ?? lineHeight
        new.before = other.before ?? before
        new.after = other.after ?? after
        new.indent = other.indent ?? indent
        new.firstLine = other.firstLine ?? firstLine
        new.list = other.list ?? list
        new.level = other.level ?? level
        new.startsPage = other.startsPage ?? startsPage
        return new
    }
}

extension WordTextStyle {
    fileprivate func replaced(by other: WordTextStyle) -> WordTextStyle {
        var new = self
        new.isBold = other.isBold ?? isBold
        new.isItalic = other.isItalic ?? isItalic
        new.underline = other.underline ?? underline
        new.isStruck = other.isStruck ?? isStruck
        new.position = other.position ?? position
        new.color = other.color ?? color
        new.highlight = other.highlight ?? highlight
        new.size = other.size ?? size
        new.font = other.font ?? font
        return new
    }
}

/// How a table and its cells look. The page has rules for these names.
struct TableLook: Sendable {
    private var rules = PageCSS()
    var css: String? { rules.text }

    init(_ properties: XMLElement?, styles: [XMLElement], fonts: ThemeFonts) {
        let sides = [
            "top": "top", "bottom": "bottom", "left": "left", "start": "left", "right": "right", "end": "right",
            "insideH": "inner-h", "insideV": "inner-v",
        ]
        for source in styles.map({ $0.first("w:tblPr") }) + [properties] {
            for border in source?.first("w:tblBorders")?.elements ?? [] {
                guard let side = sides[String(border.name.dropFirst(2))] else { continue }
                rules["--" + side] = PageCSS.border(border)
            }
        }
        for style in styles {
            let layout = WordLayout(style.first("w:pPr"))
            if let after = layout.after { rules["--after"] = PageCSS.points(after) }
            if let line = layout.lineHeight { rules["--line"] = PageCSS.height(line) }
        }
        let parts = Self.parts(of: properties?.first("w:tblLook"))
        for style in styles.flatMap({ $0.all("w:tblStylePr") }) {
            guard let kind = style["w:type"], let name = parts[kind] else { continue }
            var text = PageCSS()
            text.add(text: style.first("w:rPr"), fonts: fonts)
            if let weight = text["font-weight"] { rules["--\(name)-weight"] = weight }
            if let color = text["color"] { rules["--\(name)-color"] = color }
            if let fill = PageCSS.color(style.at("w:tcPr", "w:shd")?["w:fill"]) { rules["--\(name)-fill"] = fill }
        }
    }

    /// Which parts of the table have a look of their own.
    private static func parts(of look: XMLElement?) -> [String: String] {
        let bits = look?["w:val"].flatMap { Int($0, radix: 16) } ?? 0
        func isOn(_ name: String, _ bit: Int) -> Bool {
            look?[name].map { ["1", "true", "on"].contains($0) } ?? (bits & bit != 0)
        }
        var parts: [String: String] = [:]
        if isOn("w:firstRow", 0x20) { parts["firstRow"] = "head" }
        if isOn("w:firstColumn", 0x80) { parts["firstCol"] = "side" }
        // Every second row. The row with the headings does not count.
        if !isOn("w:noHBand", 0x200) { parts["band1Horz"] = parts["firstRow"] == nil ? "odd" : "band" }
        return parts
    }

    func css(ofCell properties: XMLElement?) -> String? {
        guard let properties else { return nil }
        var css = PageCSS()
        if let fill = PageCSS.color(properties.first("w:shd")?["w:fill"]) { css["background-color"] = fill }
        for side in ["top", "bottom", "left", "right"] {
            guard let border = properties.first("w:tcBorders")?.first("w:" + side) else { continue }
            css["border-" + side] = PageCSS.border(border)
        }
        switch properties.first("w:vAlign")?["w:val"] {
        case "center": css["vertical-align"] = "middle"
        case "bottom": css["vertical-align"] = "bottom"
        default: break
        }
        return css.text
    }
}
