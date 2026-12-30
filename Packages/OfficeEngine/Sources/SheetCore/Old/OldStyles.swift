import FormulaCore
import OOXMLCore

/// Fonts, colors, lines and formats of an old Excel file, turned into those of a new one.
struct OldStyles {
    private static let lineNames = [
        "none", "thin", "medium", "dashed", "dotted", "thick", "double", "hair", "mediumDashed", "dashDot",
        "mediumDashDot", "dashDotDot", "mediumDashDotDot", "slantDashDot",
    ]
    private static let patterns = [
        "none", "solid", "mediumGray", "darkGray", "lightGray", "darkHorizontal", "darkVertical", "darkDown",
        "darkUp", "darkGrid", "darkTrellis", "lightHorizontal", "lightVertical", "lightDown", "lightUp", "lightGrid",
        "lightTrellis", "gray125", "gray0625",
    ]
    private static let horizontal = [
        nil, "left", "center", "right", "fill", "justify", "centerContinuous", "distributed",
    ]
    private static let vertical = ["top", "center", nil, "justify", "distributed"]
    /// The color of the system.
    private static let automatic = 0x7FFF

    private struct Fill: Hashable {
        var pattern = 0, color = 0, back = 0
    }

    private struct Lines: Hashable {
        /// Left, right, top, bottom: style and color.
        var styles = [0, 0, 0, 0], colors = [0, 0, 0, 0]
    }

    private var fonts: [XMLElement] = [], formats: [(id: Int, code: String)] = []
    // Excel expects the first two, whatever the file needs.
    private var fills = [Fill(), Fill(pattern: 17)], fillPlaces: [Fill: Int] = [Fill(): 0]
    private var lines = [Lines()], linePlaces: [Lines: Int] = [Lines(): 0]
    private(set) var looks: [XMLElement] = []
    private var palette: [UInt32] = []

    mutating func addFont(_ data: [UInt8], name: String) {
        let flags = data.number16(2), color = data.number16(4)
        let lines = [1: "single", 2: "double", 33: "singleAccounting", 34: "doubleAccounting"]
        let places = [1: "superscript", 2: "subscript"]
        var parts: [XMLElement] = []
        if data.number16(6) >= 600 { parts.append(XMLElement("b")) }
        if flags & 2 != 0 { parts.append(XMLElement("i")) }
        if flags & 8 != 0 { parts.append(XMLElement("strike")) }
        if data.count > 10, let line = lines[Int(data[10])] { parts.append(XMLElement("u", ["val": line])) }
        if let place = places[data.number16(8)] { parts.append(XMLElement("vertAlign", ["val": place])) }
        parts.append(XMLElement("sz", ["val": CSVWriter.text(of: Double(max(data.number16(0), 20)) / 20)]))
        if color != Self.automatic { parts.append(XMLElement("color", ["indexed": "\(color)"])) }
        parts.append(XMLElement("name", ["val": name.isEmpty ? "Arial" : name]))
        fonts.append(XMLElement("font", [:], parts))
    }

    mutating func addFormat(_ id: Int, _ code: String) {
        // The short date is different in each country, so the file does not decide.
        if id != 14, id != 22, id != 0 { formats.append((id, code)) }
    }

    mutating func setPalette(_ data: [UInt8]) {
        palette = (0..<min(data.number16(0), 56)).map { index in
            let color = data.number32(2 + index * 4)
            return (color & 0xFF) << 16 | color & 0xFF00 | (color >> 16) & 0xFF
        }
    }

    // MARK: Looks

    mutating func addLook(_ data: [UInt8], isOld: Bool) {
        let (fill, lines) = isOld ? Self.oldSurface(data) : Self.surface(data)
        // The list has no fifth font.
        let font = data.number16(0)
        var look = XMLElement("xf", [
            "numFmtId": "\(data.number16(2))", "fontId": "\(font > 4 ? font - 1 : font)",
            "fillId": "\(place(of: fill))", "borderId": "\(place(of: lines))", "xfId": "0", "applyNumberFormat": "1",
            "applyFont": "1", "applyFill": "1", "applyBorder": "1", "applyAlignment": "1",
        ])
        let placing = data.number16(6), more = isOld ? 0 : data.number16(8)
        let across = Self.horizontal[placing & 7], down = placing >> 4 & 7, turn = isOld ? 0 : placing >> 8
        let alignment = XMLElement("alignment", [
            "horizontal": across, "vertical": Self.vertical.indices.contains(down) ? Self.vertical[down] : nil,
            "textRotation": turn > 0 && (turn <= 180 || turn == 255) ? "\(turn)" : nil,
            "wrapText": placing & 8 != 0 ? "1" : nil, "indent": more & 15 > 0 ? "\(more & 15)" : nil,
            "shrinkToFit": more & 16 != 0 ? "1" : nil,
        ])
        var parts: [XMLElement] = []
        if !alignment.attributes.isEmpty { parts.append(alignment) }
        if data.number16(4) & 1 == 0 { parts.append(XMLElement("protection", ["locked": "0"])) }
        look.children = parts.map(XMLNode.element)
        looks.append(look)
    }

    private static func surface(_ data: [UInt8]) -> (Fill, Lines) {
        let first = Int(data.number32(10)), second = Int(data.number32(14)), colors = data.number16(18)
        let fill = Fill(pattern: second >> 26 & 63, color: colors & 127, back: colors >> 7 & 127)
        let lines = Lines(
            styles: [first & 15, first >> 4 & 15, first >> 8 & 15, first >> 12 & 15],
            colors: [first >> 16 & 127, first >> 23 & 127, second & 127, second >> 7 & 127]
        )
        return (fill, lines)
    }

    /// Before Excel 97.
    private static func oldSurface(_ data: [UInt8]) -> (Fill, Lines) {
        let first = Int(data.number32(8)), second = Int(data.number32(12))
        let fill = Fill(pattern: first >> 16 & 63, color: first & 127, back: first >> 7 & 127)
        let lines = Lines(
            styles: [second >> 3 & 7, second >> 6 & 7, second & 7, first >> 22 & 7],
            colors: [second >> 16 & 127, second >> 23 & 127, second >> 9 & 127, first >> 25 & 127]
        )
        return (fill, lines)
    }

    private mutating func place(of fill: Fill) -> Int {
        // Without a pattern, the colors say nothing.
        let fill = fill.pattern == 0 ? Fill() : fill
        if let place = fillPlaces[fill] { return place }
        fills.append(fill)
        fillPlaces[fill] = fills.count - 1
        return fills.count - 1
    }

    private mutating func place(of new: Lines) -> Int {
        if let place = linePlaces[new] { return place }
        lines.append(new)
        linePlaces[new] = lines.count - 1
        return lines.count - 1
    }

    // MARK: Writing

    var xml: XMLElement {
        func list(_ name: String, _ parts: [XMLElement]) -> XMLElement {
            XMLElement(name, ["count": "\(parts.count)"], parts)
        }
        let plain = XMLElement("xf", ["numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0"])
        let usual = XMLElement("font", [:], [XMLElement("sz", ["val": "10"]), XMLElement("name", ["val": "Arial"])])
        let first = XMLElement("xf", [
            "numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0", "xfId": "0",
        ])
        var parts: [XMLElement] = []
        if !formats.isEmpty {
            parts.append(list("numFmts", formats.map { id, code in
                XMLElement("numFmt", ["numFmtId": "\(id)", "formatCode": code])
            }))
        }
        parts.append(list("fonts", fonts.isEmpty ? [usual] : fonts))
        parts.append(list("fills", fills.map(Self.xml)))
        parts.append(list("borders", lines.map(Self.xml)))
        parts.append(list("cellStyleXfs", [plain]))
        parts.append(list("cellXfs", looks.isEmpty ? [first] : looks))
        parts.append(list("cellStyles", [
            XMLElement("cellStyle", ["name": "Normal", "xfId": "0", "builtinId": "0"]),
        ]))
        if !palette.isEmpty {
            // The first eight are always the same, and come twice in new files.
            let all = SheetPalette.firstColors + palette
            let colors = all.map { XMLElement("rgbColor", ["rgb": SheetColor.rgb($0).xml("x")["rgb"]]) }
            parts.append(XMLElement("colors", [:], [XMLElement("indexedColors", [:], colors)]))
        }
        return XMLElement("styleSheet", ["xmlns": Workbook.namespace], parts)
    }

    private static func xml(_ fill: Fill) -> XMLElement {
        let name = patterns.indices.contains(fill.pattern) ? patterns[fill.pattern] : "solid"
        let colors = ["none", "gray125"].contains(name) ? [] : [
            XMLElement("fgColor", ["indexed": "\(fill.color)"]), XMLElement("bgColor", ["indexed": "\(fill.back)"]),
        ]
        return XMLElement("fill", [:], [XMLElement("patternFill", ["patternType": name], colors)])
    }

    private static func xml(_ lines: Lines) -> XMLElement {
        var edges = ["left", "right", "top", "bottom"].enumerated().map { index, edge in
            let style = lines.styles[index]
            guard style > 0, style < lineNames.count else { return XMLElement(edge) }
            return XMLElement(edge, ["style": lineNames[style]], [
                XMLElement("color", ["indexed": "\(lines.colors[index])"]),
            ])
        }
        edges.append(XMLElement("diagonal"))
        return XMLElement("border", [:], edges)
    }
}
