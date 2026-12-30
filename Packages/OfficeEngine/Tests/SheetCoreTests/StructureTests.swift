import Foundation
import FormulaCore
import OOXMLCore
import Testing
@testable import SheetCore

/// Rows, columns and sheets that come and go, and everything that names them.
struct StructureTests {
    private static let drawing = """
        <xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"><xdr:twoCellAnchor>\
        <xdr:from><xdr:col>4</xdr:col><xdr:colOff>5</xdr:colOff><xdr:row>4</xdr:row><xdr:rowOff>6</xdr:rowOff>\
        </xdr:from>\
        <xdr:to><xdr:col>8</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>9</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>\
        </xdr:twoCellAnchor></xdr:wsDr>
        """
    private static let comments = """
        <comments xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><authors><author>Aman</author>\
        </authors><commentList><comment ref="A3" authorId="0"><text><r><t>Barla</t></r></text></comment></commentList>\
        </comments>
        """
    private static let sheet = """
        <cols><col min="1" max="1" width="30" customWidth="1"/><col min="3" max="3" width="5" customWidth="1"/></cols>
        <sheetData><row r="1"><c r="A1"><v>1</v></c><c r="B1"><f>SUM(A1:A3)</f><v>6</v></c></row>\
        <row r="2"><c r="A2"><v>2</v></c></row><row r="3"><c r="A3"><v>3</v></c><c r="C3"><f>A3*2</f><v>6</v></c></row>\
        </sheetData><mergeCells count="2"><mergeCell ref="D1:E1"/><mergeCell ref="D3:E4"/></mergeCells>
        <conditionalFormatting sqref="A1:A3 C3"><cfRule type="expression" priority="1"><formula>$A3&gt;1</formula>\
        </cfRule></conditionalFormatting>
        <dataValidations count="1"><dataValidation type="list" sqref="A2"><formula1>$C$1:$C$9</formula1>\
        </dataValidation>\
        </dataValidations><hyperlinks><hyperlink ref="A3" location="One!A3"/></hyperlinks>
        """

    private func open(_ files: TestBook) throws -> Workbook {
        let names = "<definedNames><definedName name=\"baha\">One!$A$3</definedName></definedNames>"
        return try Workbook(files.file(
            [("One", Self.sheet),
             ("Iki sany", "<sheetData><row r=\"1\"><c r=\"A1\"><f>One!A3+baha</f></c></row></sheetData>")],
            names: names, parts: [
                ("/xl/drawings/drawing1.xml", "drawing+xml", "drawing", 0, Self.drawing),
                ("/xl/comments1.xml", "spreadsheetml.comments+xml", "comments", 0, Self.comments),
            ]
        ))
    }

    @Test func insertsRows() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try open(files)
        try book.insert(.rows, at: 2, count: 2, in: 1)
        #expect(book["A5"] == .number(3) && book["A3"] == .empty)
        #expect(book.formula("B1") == "SUM(A1:A5)" && book.formula("C5") == "A5*2")
        #expect(book.formula("A1", sheet: 1) == "One!A5+baha" && book.names.map(\.text) == ["One!$A$5"])
        #expect(book.sheets[0].merges == [range("D1:E1"), range("D5:E6")])
        #expect(book.sheets[0].comments[cell("A5")] == SheetComment(author: "Aman", text: "Barla"))
        let (again, package) = try files.again(book)
        let root = try #require(try package.xml(of: PartName("/xl/worksheets/sheet1.xml")))
        #expect(root.first("conditionalFormatting")?["sqref"] == "A1:A5 C5")
        #expect(root.at("conditionalFormatting", "cfRule", "formula")?.text == "$A5>1")
        #expect(root.at("dataValidations", "dataValidation", "formula1")?.text == "$C$1:$C$11")
        #expect(root.at("hyperlinks", "hyperlink")?["location"] == "One!A5")
        let anchor = try #require(try package.xml(of: PartName("/xl/drawings/drawing1.xml"))?.elements.first)
        #expect(anchor.at("xdr:from", "xdr:row")?.text == "6" && anchor.at("xdr:from", "xdr:col")?.text == "4")
        #expect(anchor.at("xdr:from", "xdr:rowOff")?.text == "6")
        #expect(again.sheets[0].comments.keys.map(\.name) == ["A5"])
    }

    @Test func deletesRows() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try open(files)
        try book.delete(.rows, at: 2, count: 1, in: 1)
        #expect(book.formula("B1") == "SUM(A1:A2)" && book.formula("A1", sheet: 1) == "One!#REF!+baha")
        #expect(book.sheets[0].merges == [range("D1:E1"), range("D3:E3")] && book.sheets[0].comments.isEmpty)
        let package = try files.again(book).package
        let root = try #require(try package.xml(of: PartName("/xl/worksheets/sheet1.xml")))
        #expect(root.first("hyperlinks") == nil && root.first("conditionalFormatting")?["sqref"] == "A1:A2")
        #expect(try package.xml(of: PartName("/xl/comments1.xml"))?.first("commentList")?.elements.isEmpty == true)
    }

    @Test func movesColumns() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try open(files)
        try book.insert(.columns, at: 1, count: 1, in: 1)
        #expect(book.formula("C1") == "SUM(A1:A3)" && book.formula("D3") == "A3*2")
        // The new one is as wide as the one in front of it.
        #expect(book.sheets[0].columnRuns.map(\.columns) == [0...1, 3...3])
        try book.delete(.columns, at: 0, count: 1, in: 1)
        #expect(book.formula("B1") == "SUM(#REF!)" && book.sheets[0].columnRuns.map(\.columns) == [0...0, 2...2])
    }

    @Test func newRowsLookLikeTheOneAbove() throws {
        var book = try Workbook.with(["A1": "1"])
        try book.change(look: .bold(true), in: [range("A1")], of: 1)
        try book.insert(.rows, at: 1, count: 2, in: 1)
        #expect(book.look("A2").isBold && book.look("A3").isBold && book["A3"] == .empty && !book.look("A4").isBold)
    }

    @Test func changesSheets() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try open(files)
        try book.rename(1, to: "Täze ýyl")
        #expect(book.formula("A1", sheet: 1) == "'Täze ýyl'!A3+baha" && book.names[0].text == "'Täze ýyl'!$A$3")
        #expect(throws: SheetProblem.sheetNameTaken) { try book.rename(1, to: "IKI SANY") }
        #expect(throws: SheetProblem.sheetName) { try book.rename(1, to: "a/b") }
        let duplicate = book.duplicate(sheet: 1)
        let copy = try #require(duplicate), new = book.addSheet(after: copy)
        #expect(book.sheets.map(\.name) == ["Täze ýyl", "Täze ýyl (2)", "Sheet1", "Iki sany"])
        book.move(sheet: new, to: 0)
        try book.delete(sheet: 1)
        #expect(book.formula("A1", sheet: 2) == "#REF!+baha")
        let (again, package) = try files.again(book)
        #expect(again.sheets.map(\.name) == ["Sheet1", "Täze ýyl (2)", "Iki sany"])
        #expect(again["A2", sheet: 1] == .number(2))
        #expect(!package.contains(PartName("/xl/comments1.xml")))
        #expect(!package.contains(PartName("/xl/drawings/drawing1.xml")))
        try book.delete(sheet: 2)
        try book.delete(sheet: copy)
        #expect(throws: SheetProblem.lastSheet) { try book.delete(sheet: new) }
    }

    @Test func tablesCanGrowButNotBreak() throws {
        let files = try TestBook()
        defer { files.remove() }
        let table = """
            <table xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
            id="1" name="T" displayName="Satuw" \
            ref="A1:B4" totalsRowCount="1"><autoFilter ref="A1:B3"/>\
            <tableColumns count="2"><tableColumn id="1" name="At"/>\
            <tableColumn id="2" name="Jemi"/></tableColumns></table>
            """
        var book = try Workbook(files.file(
            [("One", "<sheetData/>")], parts: [("/xl/tables/table1.xml", "spreadsheetml.table+xml", "table", 0, table)]
        ))
        let old = try #require(book.sheets[0].tables.first)
        #expect(old.area("Jemi", row: 1) == range("B2:B3") && old.area("#All", row: 1) == range("A1:B4"))
        #expect(old.area("[#This Row],[At]", row: 2) == range("A3"))
        #expect(old.area("[#Totals],[Jemi]", row: 0) == range("B4"))
        #expect(old.area("[At]:[Jemi]", row: 0) == range("A2:B3") && old.area("Başga", row: 0) == nil)
        #expect(throws: SheetProblem.tableInTheWay) { try book.insert(.columns, at: 1, count: 1, in: 1) }
        #expect(throws: SheetProblem.tableInTheWay) { try book.delete(.rows, at: 0, count: 1, in: 1) }
        try book.insert(.rows, at: 2, count: 3, in: 1)
        #expect(book.sheets[0].tables.first?.range == range("A1:B7"))
        let xml = try files.again(book).package.xml(of: PartName("/xl/tables/table1.xml"))
        #expect(xml?["ref"] == "A1:B7" && xml?.first("autoFilter")?["ref"] == "A1:B6")
    }

    @Test func copiesCells() throws {
        var book = try Workbook.with(["A1": "1", "A2": "=A1+$A$1", "C9": "x"])
        try book.change(look: .bold(true), in: [range("A2")], of: 1)
        let clip = try #require(try book.clip(range("A1:A2"), of: 1))
        #expect(clip.text == "1\n")
        try book.paste(clip, at: range("C1:D4"), of: 1)
        #expect(book.formula("D4") == "D3+$A$1" && book["C3"] == .number(1) && book.look("C2").isBold)
        try book.paste(clip, .values, at: range("F1"), of: 1)
        #expect(book["F1"] == .number(1) && book.formula("F2") == nil && !book.look("F2").isBold)
    }

    @Test func cutCellsStayNamed() throws {
        var book = try Workbook.with(["A1": "1", "A2": "=A1", "B1": "=A2*2", "B2": "=B1"])
        let new = book.addSheet(named: "Iki")
        let clip = try #require(try book.clip(range("A2"), of: 1, isCut: true))
        try book.paste(clip, at: range("D5"), of: 1)
        #expect(book.formula("D5") == "A1" && book.formula("B1") == "D5*2" && book.formula("A2") == nil)
        let second = try #require(try book.clip(range("B1:B2"), of: 1, isCut: true))
        try book.paste(second, at: range("A1"), of: new)
        #expect(book.formula("A1", sheet: 1) == "Sheet1!D5*2" && book.formula("A2", sheet: 1) == "Iki!A1")
    }

    @Test func fillsPatterns() throws {
        var book = try Workbook.with([
            "A1": "1", "A2": "3", "B1": "Topar 08", "C1": "=A1*2", "D1": "01.02.2027", "E1": "a", "E2": "b", "F1": "5",
        ])
        for (from, to) in [("A1:A2", "A1:A5"), ("B1", "B1:B3"), ("C1", "C1:C2"), ("D1", "D1:D3"), ("E1:E2", "E1:E5"),
            ("F1", "F1:F2")] { try book.fill(from: range(from), to: range(to), of: 1) }
        #expect(book["A5"] == .number(9) && book["B3"] == .text("Topar 10") && book.formula("C2") == "A2*2")
        #expect(book["D3"] == .number(46_421) && book["E5"] == .text("a") && book["F2"] == .number(5))
        #expect(book.look("D3").format.isTime)
    }

    @Test func pastesTexts() throws {
        var book = Workbook()
        try book.paste(texts: [["1", "Söz"], ["=1+", "=A1"]], at: cell("B2"), of: 1)
        #expect(book["B2"] == .number(1) && book["B3"] == .text("=1+") && book.formula("C3") == "A1")
    }
}
