import Foundation
import FormulaCore
import OOXMLCore
@testable import SheetCore
import Testing

/// Numbers at the end of all numbers, and other things that only a damaged file has.
struct DamagedBookTests {
    private static let huge = ["9223372036854775807", "-9223372036854775808", "4294967295", "1e300", "nan", "-inf"]

    private func book(_ xml: String, names: String = "", styles: String? = nil) throws -> Workbook {
        let files = try TestBook()
        defer { files.remove() }
        return try Workbook(files.file([("Hasabat", xml)], names: names, styles: styles))
    }

    @Test(arguments: huge) func readsLayoutsWithHugeNumbers(_ number: String) throws {
        let book = try book("""
        <sheetFormatPr defaultColWidth="\(number)" baseColWidth="\(number)" defaultRowHeight="\(number)"/><cols>\
        <col min="\(number)" max="\(number)" width="8"/><col min="2" max="3" width="\(number)" style="\(number)"/>\
        </cols><sheetData><row r="1" ht="\(number)" s="\(number)" customFormat="1"><c r="A1" s="\(number)"><v>1</v>\
        </c></row></sheetData><autoFilter ref="A1:C9"><filterColumn colId="\(number)"/></autoFilter>\
        <pageSetup scale="\(number)" fitToWidth="\(number)" fitToHeight="\(number)"/>\
        <rowBreaks><brk id="\(number)"/></rowBreaks>
        """)
        let sheet = book.sheets[0], columns = sheet.columnAxis, rows = sheet.rowAxis
        #expect(columns.end(of: CellPosition.columns - 1) <= Double(CellPosition.columns) * Sheet.widestColumn)
        #expect(columns.end(of: 5) >= 0 && rows.end(of: 5) >= 0 && rows.end(of: 5) <= 6 * Sheet.highestRow)
        let hasConditions = sheet.filters.contains { !$0.conditions.isEmpty }
        #expect(!hasConditions)
        let setup = SheetPrintSetup(sheet, names: [])
        let range = CellRange(rows: 0...20, columns: 0...5)
        let plan = try SheetPrintPlan(setup, used: range, columns: columns, rows: rows)
        #expect(plan.pages.allSatisfy { $0.scale > 0 && $0.scale <= 4 })
    }

    @Test(arguments: huge) func readsBooksWithHugeNumbers(_ number: String) throws {
        // The workbook reads what is unchanged from the file, so it has to stay.
        let files = try TestBook()
        defer { files.remove() }
        let book = try Workbook(files.file(
            [("Hasabat", "<sheetData><row r=\"1\"><c r=\"A1\" s=\"1\"><v>1</v></c></row></sheetData>")],
            names: "<definedNames><definedName name=\"a\" localSheetId=\"\(number)\">1</definedName></definedNames>",
            styles: """
            <numFmts><numFmt numFmtId="\(number)" formatCode="0.0"/></numFmts><fonts><font><sz val="\(number)"/>\
            <color theme="\(number)" tint="\(number)"/></font></fonts><cellXfs><xf/><xf numFmtId="\(number)" \
            fontId="0" applyFont="1"/></cellXfs>
            """
        ))
        let look = book.styles[look: 1]
        #expect((1...409).contains(look.fontSize))
        #expect(book.names.isEmpty && book.active == 1)
        _ = look.textColor.flatMap(book.styles.palette.rgb)
        var changed = book
        try changed.change(look: .format("0.000"), in: [CellRange(CellPosition(row: 0, column: 0))], of: 1)
        #expect(try files.again(changed).book["A1"] == .number(1))
    }

    @Test func refusesRowsThatAreNotThere() {
        for number in ["0", "-1", "1048577", "4294967295"] {
            #expect(throws: OfficeError.damaged) {
                try book("<sheetData><row r=\"\(number)\"><c><v>1</v></c></row></sheetData>")
            }
        }
    }

    @Test func putsCellsInOrder() throws {
        let cells = (0..<5_000).reversed().map { column in
            "<c r=\"\(CellPosition(row: 0, column: column).name)\"><v>\(column)</v></c>"
        }.joined()
        let book = try book("<sheetData><row r=\"1\">\(cells)<c r=\"C1\"><v>7</v></c></row></sheetData>")
        #expect(book["A1"] == .number(0) && book["C1"] == .number(7) && book["D1"] == .number(3))
        #expect(book.sheets[0].grid.count == 5_000)
    }

    @Test func oldFilesNeedASheetWhereTheySayItIs() throws {
        let url = try #require(Bundle.module.url(forResource: "Files/old", withExtension: "xls"))
        var bytes = [UInt8](try Data(contentsOf: url))
        // The list of sheets has the place first, and the name eight bytes later.
        let name = "B\u{FD}ujet".unicodeScalars.map { UInt8($0.value & 0xFF) }
        let place = try #require(bytes.indices.dropLast(30).first { place in
            bytes[place] == 0x85 && bytes[place + 1] == 0 && Array(bytes[place + 12..<place + 18]) == name
        })
        // Now the first sheet begins one byte later than there is one.
        bytes[place + 4] &+= 1
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".xls")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data(bytes).write(to: file)
        #expect(throws: OfficeError.damaged) { try Workbook(old: file) }
    }
}
