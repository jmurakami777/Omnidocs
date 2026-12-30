import OOXMLCore

/// The properties of a paragraph (`w:pPr`) in both directions. The file counts in twentieths of a point.
extension WordLayout {
    /// Office fixes the order of these elements.
    static let order = [
        "w:pStyle", "w:keepNext", "w:keepLines", "w:pageBreakBefore", "w:framePr", "w:widowControl", "w:numPr",
        "w:suppressLineNumbers", "w:pBdr", "w:shd", "w:tabs", "w:suppressAutoHyphens", "w:kinsoku", "w:wordWrap",
        "w:overflowPunct", "w:topLinePunct", "w:autoSpaceDE", "w:autoSpaceDN", "w:bidi", "w:adjustRightInd",
        "w:snapToGrid", "w:spacing", "w:ind", "w:contextualSpacing", "w:mirrorIndents", "w:suppressOverlap", "w:jc",
        "w:textDirection", "w:textAlignment", "w:textboxTightWrap", "w:outlineLvl", "w:divId", "w:cnfStyle", "w:rPr",
        "w:sectPr", "w:pPrChange",
    ]

    init(_ properties: XMLElement?) {
        self.init(style: properties?.first("w:pStyle")?["w:val"])
        guard let properties else { return }
        alignment = properties.first("w:jc")?["w:val"].flatMap(Self.alignment)
        startsPage = properties.flag("w:pageBreakBefore", attribute: "w:val")
        if let spacing = properties.first("w:spacing") {
            before = Self.points(spacing["w:before"])
            after = Self.points(spacing["w:after"])
            // Other rules give a height in points. The page shows them, but cannot change them.
            if spacing["w:lineRule"] ?? "auto" == "auto" {
                lineHeight = spacing["w:line"].flatMap(Double.init).map { ($0 / 2.4).rounded() / 100 }
            }
        }
        if let indents = properties.first("w:ind") {
            indent = Self.points(indents["w:left"] ?? indents["w:start"])
            firstLine = Self.points(indents["w:hanging"]).map { -$0 } ?? Self.points(indents["w:firstLine"])
        }
        if let numbers = properties.first("w:numPr") {
            // Number 0 takes a paragraph out of the list of its style.
            list = numbers.first("w:numId")?["w:val"].map { $0 == "0" ? "" : $0 }
            level = numbers.first("w:ilvl")?["w:val"].flatMap(Int.init)
        }
    }

    private static func points(_ value: String?) -> Double? { value.flatMap(Double.init).map { $0 / 20 } }

    private static func twips(_ points: Double?) -> String? { points.map { String(Int(($0 * 20).rounded())) } }

    private static func alignment(_ value: String) -> Alignment? {
        switch value {
        case "left", "start": .left
        case "center": .center
        case "right", "end": .right
        case "both", "distribute", "thaiDistribute": .justify
        default: nil
        }
    }

    /// Changes only what is different from the original.
    /// - Parameter number: the number that the file has for a list.
    func applied(to original: XMLElement?, number: (String) -> String) -> XMLElement {
        let old = WordLayout(original)
        var new = original ?? XMLElement("w:pPr")
        func set(_ name: String, _ value: String?) {
            new = value.map { new.setting(XMLElement(name, ["w:val": $0]), order: Self.order) } ?? new.removing(name)
        }
        if style != old.style { set("w:pStyle", style) }
        if startsPage != old.startsPage {
            new = startsPage.map { isOn in
                new.setting(XMLElement("w:pageBreakBefore", ["w:val": isOn ? nil : "0"]), order: Self.order)
            } ?? new.removing("w:pageBreakBefore")
        }
        if list != old.list || level != old.level { new = settingList(in: new, number: number) }
        if before != old.before || after != old.after || lineHeight != old.lineHeight {
            new = settingSpacing(in: new, old: old)
        }
        if indent != old.indent || firstLine != old.firstLine { new = settingIndents(in: new, old: old) }
        if alignment != old.alignment {
            set("w:jc", alignment.map { $0 == .justify ? "both" : $0.rawValue })
        }
        return new
    }

    private func settingList(in properties: XMLElement, number: (String) -> String) -> XMLElement {
        guard list != nil || level != nil else { return properties.removing("w:numPr") }
        var numbers = [XMLElement("w:ilvl", ["w:val": String(level ?? 0)])]
        if let list { numbers.append(XMLElement("w:numId", ["w:val": list.isEmpty ? "0" : number(list)])) }
        return properties.setting(XMLElement("w:numPr", [:], numbers), order: Self.order)
    }

    private func settingSpacing(in properties: XMLElement, old: WordLayout) -> XMLElement {
        properties.changing("w:spacing", order: Self.order) { spacing in
            var spacing = spacing
            if before != old.before {
                spacing["w:before"] = Self.twips(before)
                spacing["w:beforeAutospacing"] = nil
                spacing["w:beforeLines"] = nil
            }
            if after != old.after {
                spacing["w:after"] = Self.twips(after)
                spacing["w:afterAutospacing"] = nil
                spacing["w:afterLines"] = nil
            }
            if lineHeight != old.lineHeight {
                spacing["w:line"] = lineHeight.map { String(Int(($0 * 240).rounded())) }
                spacing["w:lineRule"] = lineHeight == nil ? nil : "auto"
            }
            return spacing.attributes.isEmpty ? nil : spacing
        }
    }

    private func settingIndents(in properties: XMLElement, old: WordLayout) -> XMLElement {
        properties.changing("w:ind", order: Self.order) { indents in
            var indents = indents
            // These count in letters and would win against our values.
            for name in ["w:leftChars", "w:startChars", "w:firstLineChars", "w:hangingChars"] { indents[name] = nil }
            if indent != old.indent {
                indents["w:start"] = nil
                indents["w:left"] = Self.twips(indent)
            }
            if firstLine != old.firstLine {
                indents["w:hanging"] = firstLine.flatMap { $0 < 0 ? Self.twips(-$0) : nil }
                indents["w:firstLine"] = firstLine.flatMap { $0 < 0 ? nil : Self.twips($0) }
            }
            return indents.attributes.isEmpty ? nil : indents
        }
    }
}
