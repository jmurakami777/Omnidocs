import FormulaCore
import OOXMLCore

/// The looks that the cells of a file can have. New ones are added at the end, and no old one changes, so that
/// everything this app does not show stays in the file.
public struct StyleSheet: Sendable {
    private static let order = [
        "numFmts", "fonts", "fills", "borders", "cellStyleXfs", "cellXfs", "cellStyles", "dxfs", "tableStyles",
        "colors", "extLst",
    ]
    private static let fontOrder = [
        "b", "i", "strike", "condense", "extend", "outline", "shadow", "u", "vertAlign", "sz", "color", "name",
        "family", "charset", "scheme",
    ]
    private static let firstOwnFormat = 164

    private var root: XMLElement
    private var fonts, fills, borders, combinations: [XMLElement]
    private var formats: [Int: String]
    /// One for each combination.
    public private(set) var looks: [CellLook]
    public private(set) var palette: SheetPalette
    private(set) var isChanged = false
    private var known: [Request: Int] = [:]

    private struct Request: Hashable, Sendable {
        let look: Int
        let change: LookChange
    }

    /// - Parameter shortDate: what the format number 14 looks like, which is different in each country.
    init(_ xml: XMLElement?, theme: XMLElement? = nil, shortDate: String = "dd.mm.yyyy") {
        let root = xml ?? Self.empty
        self.root = root
        fonts = root.first("fonts")?.all("font") ?? []
        fills = root.first("fills")?.all("fill") ?? []
        borders = root.first("borders")?.all("border") ?? []
        combinations = root.first("cellXfs")?.all("xf") ?? []
        if combinations.isEmpty { combinations = [XMLElement("xf", ["numFmtId": "0", "fontId": "0"])] }
        palette = SheetPalette(theme: theme, styles: root)
        formats = BuiltInFormats.all
        formats[14] = shortDate
        formats[22] = shortDate + " h:mm"
        for format in root.first("numFmts")?.all("numFmt") ?? [] {
            if let id = format["numFmtId"].flatMap({ Int($0) }) { formats[id] = format["formatCode"] }
        }
        looks = []
        looks = combinations.map(look)
    }

    public subscript(look index: Int) -> CellLook { looks.indices.contains(index) ? looks[index] : looks[0] }

    private func look(_ xml: XMLElement) -> CellLook {
        func part(_ list: [XMLElement], _ name: String) -> XMLElement? {
            guard let index = xml[name].flatMap({ Int($0) }), list.indices.contains(index) else { return nil }
            return list[index]
        }
        var look = CellLook()
        if let font = part(fonts, "fontId") { look.readFont(font) }
        if let fill = part(fills, "fillId") { look.readFill(fill) }
        if let border = part(borders, "borderId") { look.readBorder(border) }
        if let alignment = xml.first("alignment") { look.readAlignment(alignment) }
        look.isLocked = !["0", "false"].contains(xml.first("protection")?["locked"])
        if let code = xml["numFmtId"].flatMap({ Int($0) }).flatMap({ formats[$0] }) { look.format = NumberFormat(code) }
        return look
    }

    // MARK: Changing

    /// - Returns: the number of the look that is the same except for the change.
    mutating func look(_ index: Int, changedBy change: LookChange) -> Int {
        let request = Request(look: index, change: change)
        if let known = known[request] { return known }
        let old = combinations.indices.contains(index) ? combinations[index] : combinations[0]
        let new = change == .plain ? combinations[0] : changed(old, by: change)
        let result: Int
        if let place = combinations.firstIndex(of: new) {
            result = place
        } else {
            result = combinations.count
            combinations.append(new)
            looks.append(look(new))
            isChanged = true
        }
        known[request] = result
        return result
    }

    private mutating func changed(_ old: XMLElement, by change: LookChange) -> XMLElement {
        switch change {
        case .plain: return old
        case .bold(let isOn): return withFont(old) { Self.set($0, "b", isOn ? [:] : nil) }
        case .italic(let isOn): return withFont(old) { Self.set($0, "i", isOn ? [:] : nil) }
        case .struck(let isOn): return withFont(old) { Self.set($0, "strike", isOn ? [:] : nil) }
        case .underline(let line):
            return withFont(old) { Self.set($0, "u", line.map { $0 == .single ? [:] : ["val": $0.rawValue] }) }
        case .fontSize(let size):
            return withFont(old) { Self.set($0, "sz", ["val": CSVWriter.text(of: size)]) }
        case .fontName(let name):
            // The others would name another font again.
            return withFont(old) { font in
                let plain = font.removing("scheme").removing("family").removing("charset")
                return Self.set(plain, "name", ["val": name])
            }
        case .textColor(let color):
            return withFont(old) { font in
                color.map { font.setting($0.xml("color"), order: Self.fontOrder) } ?? font.removing("color")
            }
        case .fill(let color): return withFill(old, color)
        case .lines(let lines): return withLines(old, lines)
        case .format(let code): return withFormat(old, code)
        case .horizontal(let place):
            return withAlignment(old) { $0["horizontal"] = place == .general ? nil : place.rawValue }
        case .vertical(let place):
            return withAlignment(old) { $0["vertical"] = place == .bottom ? nil : place.rawValue }
        case .wraps(let isOn): return withAlignment(old) { $0["wrapText"] = isOn ? "1" : nil }
        case .indent(let count): return withAlignment(old) { $0["indent"] = count > 0 ? "\(min(count, 250))" : nil }
        }
    }

    private static func set(
        _ font: XMLElement, _ name: String, _ attributes: KeyValuePairs<String, String?>?
    ) -> XMLElement {
        attributes.map { font.setting(XMLElement(name, $0), order: fontOrder) } ?? font.removing(name)
    }

    private static func number(of part: XMLElement, in list: inout [XMLElement]) -> String {
        if let index = list.firstIndex(of: part) { return "\(index)" }
        list.append(part)
        return "\(list.count - 1)"
    }

    private static func part(_ list: [XMLElement], _ combination: XMLElement, _ name: String) -> XMLElement? {
        let index = combination[name].flatMap { Int($0) } ?? 0
        return list.indices.contains(index) ? list[index] : nil
    }

    private mutating func withFont(_ old: XMLElement, _ change: (XMLElement) -> XMLElement) -> XMLElement {
        var new = old
        let font = change(Self.part(fonts, old, "fontId") ?? XMLElement("font"))
        new["fontId"] = Self.number(of: font, in: &fonts)
        new["applyFont"] = "1"
        return new
    }

    private mutating func withFill(_ old: XMLElement, _ color: SheetColor?) -> XMLElement {
        var new = old
        let pattern = color.map { color in
            XMLElement("patternFill", ["patternType": "solid"], [
                color.xml("fgColor"), XMLElement("bgColor", ["indexed": "64"]),
            ])
        } ?? XMLElement("patternFill", ["patternType": "none"])
        new["fillId"] = Self.number(of: XMLElement("fill", [:], [pattern]), in: &fills)
        new["applyFill"] = "1"
        return new
    }

    private mutating func withLines(_ old: XMLElement, _ lines: [CellLook.Edge: CellLook.Line?]) -> XMLElement {
        var new = old, border = Self.part(borders, old, "borderId") ?? XMLElement("border")
        let order = ["start", "end", "left", "right", "top", "bottom", "diagonal", "vertical", "horizontal"]
        for edge in CellLook.Edge.allCases {
            guard let line = lines[edge] else { continue }
            let color = line.map { ($0.color ?? .indexed(64)).xml("color") }
            let element = XMLElement(edge.rawValue, ["style": line?.style.rawValue], color.map { [$0] } ?? [])
            if edge == .left { border = border.removing("start") }
            if edge == .right { border = border.removing("end") }
            border = border.setting(element, order: order)
        }
        new["borderId"] = Self.number(of: border, in: &borders)
        new["applyBorder"] = "1"
        return new
    }

    private mutating func withFormat(_ old: XMLElement, _ code: String) -> XMLElement {
        var new = old
        // The lowest number, so that Excel sees its own format again.
        let known = formats.filter { $0.value == code }.keys.min()
        let id = known ?? max(Self.firstOwnFormat, (formats.keys.max() ?? 0) + 1)
        formats[id] = code
        new["numFmtId"] = "\(id)"
        new["applyNumberFormat"] = "1"
        return new
    }

    private func withAlignment(_ old: XMLElement, _ change: (inout XMLElement) -> Void) -> XMLElement {
        var new = old, alignment = old.first("alignment") ?? XMLElement("alignment")
        change(&alignment)
        new = alignment.attributes.isEmpty
            ? new.removing("alignment") : new.setting(alignment, order: ["alignment", "protection", "extLst"])
        new["applyAlignment"] = "1"
        return new
    }

    // MARK: Writing

    var xml: XMLElement {
        func list(_ name: String, _ elements: [XMLElement], keeping old: XMLElement?) -> XMLElement {
            var list = XMLElement(name, old?.attributes ?? [], elements.map(XMLNode.element))
            list["count"] = "\(elements.count)"
            return list
        }
        var root = root
        let own = formats.filter { $0.key >= Self.firstOwnFormat }.sorted { $0.key < $1.key }
        let written = Set((root.first("numFmts")?.all("numFmt") ?? []).compactMap { $0["numFmtId"] })
        let new = own.filter { !written.contains("\($0.key)") }.map { id, code in
            XMLElement("numFmt", ["numFmtId": "\(id)", "formatCode": code])
        }
        if !new.isEmpty {
            let all = (root.first("numFmts")?.all("numFmt") ?? []) + new
            root = root.setting(list("numFmts", all, keeping: root.first("numFmts")), order: Self.order)
        }
        for (name, parts) in [("fonts", fonts), ("fills", fills), ("borders", borders), ("cellXfs", combinations)] {
            root = root.setting(list(name, parts, keeping: root.first(name)), order: Self.order)
        }
        return root
    }

    private static let empty: XMLElement = {
        let font = XMLElement("font", [:], [
            XMLElement("sz", ["val": "11"]), XMLElement("name", ["val": "Calibri"]), XMLElement("family", ["val": "2"]),
        ])
        let look = ["numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0"] as KeyValuePairs<String, String?>
        return XMLElement("styleSheet", ["xmlns": Workbook.namespace], [
            XMLElement("fonts", ["count": "1"], [font]),
            // Excel expects these two, whatever the file needs.
            XMLElement("fills", ["count": "2"], ["none", "gray125"].map { name in
                XMLElement("fill", [:], [XMLElement("patternFill", ["patternType": name])])
            }),
            XMLElement("borders", ["count": "1"], [
                XMLElement("border", [:], ["left", "right", "top", "bottom", "diagonal"].map { XMLElement($0) }),
            ]),
            XMLElement("cellStyleXfs", ["count": "1"], [XMLElement("xf", look)]),
            XMLElement("cellXfs", ["count": "1"], [
                XMLElement("xf", ["numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0", "xfId": "0"]),
            ]),
            XMLElement("cellStyles", ["count": "1"], [
                XMLElement("cellStyle", ["name": "Normal", "xfId": "0", "builtinId": "0"]),
            ]),
        ])
    }()
}

/// Formats that files only name by their number.
enum BuiltInFormats {
    static let all: [Int: String] = {
        var formats = [
            0: "General", 1: "0", 2: "0.00", 3: "#,##0", 4: "#,##0.00", 5: "$#,##0_);($#,##0)",
            6: "$#,##0_);[Red]($#,##0)", 7: "$#,##0.00_);($#,##0.00)", 8: "$#,##0.00_);[Red]($#,##0.00)", 9: "0%",
            10: "0.00%", 11: "0.00E+00", 12: "# ?/?", 13: "# ??/??", 15: "d-mmm-yy", 16: "d-mmm", 17: "mmm-yy",
            18: "h:mm AM/PM", 19: "h:mm:ss AM/PM", 20: "h:mm", 21: "h:mm:ss", 37: "#,##0_);(#,##0)",
            38: "#,##0_);[Red](#,##0)", 39: "#,##0.00_);(#,##0.00)", 40: "#,##0.00_);[Red](#,##0.00)",
            45: "mm:ss", 46: "[h]:mm:ss", 47: "mm:ss.0", 48: "##0.0E+0", 49: "@",
        ]
        formats[41] = "_(* #,##0_);_(* (#,##0);_(* \"-\"_);_(@_)"
        formats[42] = "_($* #,##0_);_($* (#,##0);_($* \"-\"_);_(@_)"
        formats[43] = "_(* #,##0.00_);_(* (#,##0.00);_(* \"-\"??_);_(@_)"
        formats[44] = "_($* #,##0.00_);_($* (#,##0.00);_($* \"-\"??_);_(@_)"
        // Korea, Japan and China have their own dates here.
        for number in Array(27...31) + Array(50...54) + [57, 58] { formats[number] = "yyyy-mm-dd" }
        for number in [36, 55, 56] { formats[number] = "yyyy-mm-dd" }
        for number in 32...35 { formats[number] = "h:mm:ss" }
        return formats
    }()
}
