import Foundation
import OOXMLCore

/// Writes a new Excel file with one sheet for each table.
///
/// Text stays text: "007", "1/2" and "=A1" look in Excel as somebody has typed them here.
public struct TableWriter: Sendable {
    /// What Excel allows.
    static let mostRows = 1_048_576, mostColumns = 16_384, mostLetters = 32_767

    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let type = "application/vnd.openxmlformats-officedocument.spreadsheetml."
    private let zone: TimeZone

    public init(zone: TimeZone = .current) {
        self.zone = zone
    }

    /// `file` must not exist yet.
    public func write(_ tables: [DataTable], to file: URL) throws(OfficeError) {
        guard !tables.isEmpty, tables.allSatisfy({
            $0.rows.count < Self.mostRows && $0.columns.count <= Self.mostColumns
                && $0.rows.allSatisfy { $0.count <= Self.mostColumns }
        }) else { throw .tooLarge }
        let workbook = PartName("/xl/workbook.xml"), styles = PartName("/xl/styles.xml")
        var package = OfficePackage(), root = Relationships(of: nil), references = Relationships(of: workbook)
        _ = root.add("officeDocument", to: workbook)
        _ = references.add("styles", to: styles)
        var sheets: [XMLElement] = [], names: [String] = []
        for (index, table) in tables.enumerated() {
            let part = PartName("/xl/worksheets/sheet\(index + 1).xml")
            let name = SheetName.free(table.name, among: names)
            names.append(name)
            sheets.append(XMLElement("sheet", [
                "name": name, "sheetId": String(index + 1), "r:id": references.add("worksheet", to: part),
            ]))
            package.set(sheet(table, isFirst: index == 0), for: part, type: Self.type + "worksheet+xml")
        }
        package.set(root, of: nil)
        package.set(references, of: workbook)
        package.set(XMLElement("workbook", [
            "xmlns": Self.main, "xmlns:r": "http://schemas.openxmlformats.org/officeDocument/2006/relationships",
        ], [XMLElement("sheets", [:], sheets)]), for: workbook, type: Self.type + "sheet.main+xml")
        package.set(Self.styles, for: styles, type: Self.type + "styles+xml")
        try package.write(to: file)
    }

    // MARK: Sheet

    private func sheet(_ table: DataTable, isFirst: Bool) -> Data {
        var writer = XMLWriter()
        writer.start("worksheet", [XMLAttribute("xmlns", Self.main)])
        writer.add(XMLElement("sheetViews", [:], [
            XMLElement("sheetView", ["tabSelected": isFirst ? "1" : nil, "workbookViewId": "0"], [
                // The titles stay when somebody scrolls.
                XMLElement("pane", ["ySplit": "1", "topLeftCell": "A2", "activePane": "bottomLeft", "state": "frozen"]),
                XMLElement("selection", ["pane": "bottomLeft", "activeCell": "A2", "sqref": "A2"]),
            ]),
        ]))
        writer.add(XMLElement("sheetFormatPr", ["defaultRowHeight": "15"]))
        if !table.columns.isEmpty {
            writer.add(XMLElement("cols", [:], table.columns.enumerated().map { index, column in
                let number = String(index + 1), width = String(min(255, max(4, column.width)))
                return XMLElement("col", ["min": number, "max": number, "width": width, "customWidth": "1"])
            }))
        }
        writer.start("sheetData")
        add(table.columns.map { .text($0.title) }, number: 1, isTitle: true, to: &writer)
        for (index, row) in table.rows.enumerated() { add(row, number: index + 2, isTitle: false, to: &writer) }
        writer.end("sheetData")
        writer.end("worksheet")
        return writer.data
    }

    private func add(_ row: [TableValue], number: Int, isTitle: Bool, to writer: inout XMLWriter) {
        writer.start("row", [XMLAttribute("r", String(number))])
        for (column, value) in row.enumerated() {
            let place = XMLAttribute("r", CellName.column(column) + String(number))
            switch value {
            case .empty: continue
            case .number(let number) where number.isFinite: add(number, place, .number, to: &writer)
            case .number: continue
            case .date(let date): add(serial(date), place, .date, to: &writer)
            case .text(let text): add(text, place, isTitle ? .title : .text, to: &writer)
            }
        }
        writer.end("row")
    }

    private func add(_ number: Double, _ place: XMLAttribute, _ look: Look, to writer: inout XMLWriter) {
        writer.start("c", [place, look.attribute])
        writer.start("v")
        writer.text(CSVWriter.text(of: number))
        writer.end("v")
        writer.end("c")
    }

    private func add(_ text: String, _ place: XMLAttribute, _ look: Look, to writer: inout XMLWriter) {
        writer.start("c", [place, look.attribute, XMLAttribute("t", "inlineStr")])
        writer.start("is")
        writer.start("t", [XMLAttribute("xml:space", "preserve")])
        writer.text(Self.escaped(Self.shortened(text.replacing("\r\n", with: "\n"))))
        writer.end("t")
        writer.end("is")
        writer.end("c")
    }

    /// Excel counts days since the end of 1899 and knows no time zones.
    func serial(_ date: Date) -> Double {
        let local = date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))
        return local / 86_400 + 25_569
    }

    /// Excel repairs a file with a longer text, and nobody knows what is missing then.
    static func shortened(_ text: String) -> String {
        guard text.utf16.count > mostLetters else { return text }
        var length = 0
        let start = text.prefix { character in
            length += character.utf16.count
            return length < mostLetters
        }
        return start + "…"
    }

    /// Excel reads "_x0041_" as the letter with this number. The first line has to be marked when it is meant so.
    static func escaped(_ text: String) -> String {
        text.replacing(/_(?=x[0-9A-Fa-f]{4}_)/, with: "_x005F_")
    }

    // MARK: Looks

    /// The places in the list of looks below.
    private enum Look: Int {
        case title = 1, text, number, date

        var attribute: XMLAttribute { XMLAttribute("s", String(rawValue)) }
    }

    private static var styles: XMLElement {
        func font(isBold: Bool) -> XMLElement {
            XMLElement("font", [:], (isBold ? [XMLElement("b")] : []) + [
                XMLElement("sz", ["val": "11"]), XMLElement("name", ["val": "Calibri"]),
                XMLElement("family", ["val": "2"]),
            ])
        }
        func look(_ format: String, font: String = "0", fill: String = "0", wraps: Bool = false) -> XMLElement {
            XMLElement("xf", [
                "numFmtId": format, "fontId": font, "fillId": fill, "borderId": "0", "xfId": "0",
                "applyNumberFormat": "1", "applyFont": "1", "applyFill": "1", "applyAlignment": "1",
            ], [XMLElement("alignment", ["vertical": "top", "wrapText": wraps ? "1" : nil])])
        }
        func list(_ name: String, _ elements: [XMLElement]) -> XMLElement {
            XMLElement(name, ["count": String(elements.count)], elements)
        }
        let plain = ["numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0"] as KeyValuePairs<String, String?>
        return XMLElement("styleSheet", ["xmlns": main], [
            list("numFmts", [XMLElement("numFmt", ["numFmtId": "164", "formatCode": "yyyy\\-mm\\-dd\\ hh:mm"])]),
            list("fonts", [font(isBold: false), font(isBold: true)]),
            // Excel expects the first two, whatever the file needs.
            list("fills", [
                XMLElement("fill", [:], [XMLElement("patternFill", ["patternType": "none"])]),
                XMLElement("fill", [:], [XMLElement("patternFill", ["patternType": "gray125"])]),
                XMLElement("fill", [:], [XMLElement("patternFill", ["patternType": "solid"], [
                    XMLElement("fgColor", ["rgb": "FFE3EBE4"]), XMLElement("bgColor", ["indexed": "64"]),
                ])]),
            ]),
            list("borders", [
                XMLElement("border", [:], ["left", "right", "top", "bottom", "diagonal"].map { XMLElement($0) }),
            ]),
            list("cellStyleXfs", [XMLElement("xf", plain)]),
            list("cellXfs", [
                XMLElement("xf", ["numFmtId": "0", "fontId": "0", "fillId": "0", "borderId": "0", "xfId": "0"]),
                // 49 is the format for text. A number that somebody types into such a cell stays as it is.
                look("49", font: "1", fill: "2", wraps: true), look("49", wraps: true), look("0"), look("164"),
            ]),
            list("cellStyles", [XMLElement("cellStyle", ["name": "Normal", "xfId": "0", "builtinId": "0"])]),
        ])
    }
}
