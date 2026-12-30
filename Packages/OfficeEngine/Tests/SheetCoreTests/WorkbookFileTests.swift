import Foundation
import FormulaCore
import OOXMLCore
import Testing
@testable import SheetCore

/// What is in a file, and what is still there after saving.
struct WorkbookFileTests {
    private static let sheet = """
        <sheetPr><tabColor rgb="FF00FF00"/></sheetPr><dimension ref="A1:D4"/>
        <sheetViews><sheetView showGridLines="0" workbookViewId="0"><pane ySplit="1" topLeftCell="A2" \
        activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>
        <cols><col min="2" max="3" width="20" customWidth="1" style="1"/></cols>
        <sheetData><row r="1" spans="1:4" ht="30" customHeight="1"><c r="A1" t="s"><v>0</v></c>\
        <c r="B1" t="s" s="1"><v>1</v></c><c r="C1" t="b"><v>1</v></c><c r="D1" t="e"><v>#N/A</v></c></row>
        <row r="2"><c r="A2"><v>1.5</v></c><c r="B2"><f t="shared" ref="B2:B4" si="0">A2*$A$2</f><v>2.25</v></c>\
        <c r="C2" t="str"><f>A1&amp;"!"</f><v>Baha!</v></c><c r="D2" t="inlineStr"><is><t>Ösüş</t></is></c></row>
        <row r="3"><c r="A3"><v>2</v></c><c r="B3"><f t="shared" si="0"/><v>3</v></c></row>
        <row r="4" hidden="1"><c r="A4"><v>3</v></c><c r="B4" cm="7"><f t="shared" si="0"/><v>4.5</v></c></row>\
        </sheetData>
        <mergeCells count="1"><mergeCell ref="C3:D4"/></mergeCells>
        <conditionalFormatting sqref="A2:A4"><cfRule type="expression" priority="1">\
        <formula>A2&gt;$A$2</formula></cfRule>\
        </conditionalFormatting>
        <extLst><ext uri="{1}"><new:thing xmlns:new="urn:new" value="1"/></ext></extLst>
        """
    private static let texts = """
        <si><t>Baha</t></si><si><r><rPr><b/></rPr><t>Ulgam </t></r><r><t>한국어</t></r><rPh sb="0" eb="1"><t>x</t>\
        </rPh></si>
        """
    private static let styles = """
        <fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="14"/><color theme="4" \
        tint="-0.25"/><name val="Arial"/></font></fonts>
        <fills count="3"><fill><patternFill patternType="none"/></fill><fill>\
        <patternFill patternType="gray125"/></fill>\
        <fill><patternFill patternType="solid"><fgColor rgb="FFFFFF00"/></patternFill></fill></fills>
        <borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
        <cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
        <cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>\
        <xf numFmtId="4" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1"><alignment horizontal="center" \
        wrapText="1"/></xf></cellXfs>
        """

    private func open(_ files: TestBook) throws -> Workbook {
        try Workbook(files.file(
            [("Satuw", Self.sheet), ("Two", "<sheetData/>")], texts: Self.texts, styles: Self.styles
        ))
    }

    @Test func readsCells() throws {
        let files = try TestBook()
        defer { files.remove() }
        let book = try open(files), sheet = book.sheets[0]
        #expect(book.sheets.map(\.name) == ["Satuw", "Two"])
        #expect(book["A1"] == .text("Baha") && book["B1"] == .text("Ulgam 한국어"))
        #expect(book["C1"] == .bool(true) && book["D1"] == .error(.missing) && book["D2"] == .text("Ösüş"))
        #expect(book["B4"] == .number(4.5) && book["C2"] == .text("Baha!"))
        #expect(["B2", "B3", "B4"].map { book.formula($0) } == ["A2*$A$2", "A3*$A$2", "A4*$A$2"])
        #expect(sheet.frozen == (1, 0) && sheet.hidesGridLines && sheet.merges == [range("C3:D4")])
        #expect(sheet.isHidden(row: 3) && !sheet.isHidden(row: 2))
        #expect(sheet.tabColor == .rgb(0x00FF00))
        #expect(sheet.notShown == ["Colors that depend on values"])
        #expect(sheet.columnRuns.map(\.columns) == [1...2])
        #expect(sheet.grid[row: 0].flatMap { sheet.height(of: $0) } == 30)
    }

    @Test func readsLooks() throws {
        let files = try TestBook()
        defer { files.remove() }
        let book = try open(files), look = book.look("B1")
        #expect(look.isBold && look.fontSize == 14 && look.fontName == "Arial" && look.wraps)
        #expect(look.horizontal == .center && look.format.code == "#,##0.00" && look.fill == .rgb(0xFFFF00))
        #expect(look.textColor.flatMap { book.styles.palette.rgb($0) } == 0x2F5597)
        // Cells that are not there look like their column.
        #expect(book.look("C9").isBold && !book.look("D9").isBold)
    }

    @Test func leavesUnchangedPartsAlone() throws {
        let files = try TestBook()
        defer { files.remove() }
        let file = try files.file(
            [("Satuw", Self.sheet), ("Two", "<sheetData/>")], texts: Self.texts, styles: Self.styles
        )
        var book = try Workbook(file)
        try book.type("7", into: cell("A1"), of: 2)
        let old = try OfficePackage(file), new = try files.again(book).package
        for part in ["/xl/worksheets/sheet1.xml", "/xl/styles.xml", "/xl/sharedStrings.xml"] {
            let before = try old.data(of: PartName(part)), after = try new.data(of: PartName(part))
            #expect(before == after, "\(part)")
        }
        #expect(try files.again(book).book["A1", sheet: 1] == .number(7))
    }

    @Test func keepsWhatItDoesNotKnow() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try open(files)
        try book.type("Täze", into: cell("A3"), of: 1)
        let (again, package) = try files.again(book)
        let data = try #require(try package.data(of: PartName("/xl/worksheets/sheet1.xml")))
        let text = String(decoding: data, as: UTF8.self)
        #expect(again["A3"] == .text("Täze") && again["B1"] == .text("Ulgam 한국어"))
        #expect(text.contains("cm=\"7\"") && text.contains("urn:new") && text.contains("A2&gt;$A$2"))
        #expect(text.contains("<v>1</v>") && !text.contains("t=\"shared\""))
        let texts = try #require(try package.xml(of: PartName("/xl/sharedStrings.xml")))
        #expect(texts.all("si").count == 3 && texts.all("si")[1].first("rPh") != nil)
        #expect(again.formula("B4") == "A4*$A$2")
    }

    @Test func makesANewFile() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = Workbook(sheetName: "Hasabat")
        try book.type("Şäher", into: cell("A1"), of: 1)
        try book.type("01.02.2027", into: cell("B1"), of: 1)
        try book.type("12.5%", into: cell("C1"), of: 1)
        try book.type("=SUM(1,2)", into: cell("D1"), of: 1)
        let again = try files.again(book).book
        #expect(again.sheets.map(\.name) == ["Hasabat"] && again["A1"] == .text("Şäher"))
        #expect(again["B1"] == .number(46_419) && again.look("B1").format.isTime)
        #expect(again["C1"] == .number(0.125) && again.look("C1").format.code == "0.00%")
        #expect(again.formula("D1") == "SUM(1,2)")
    }

    @Test func asksExcelToCalculateWhenSomethingIsOld() throws {
        let files = try TestBook()
        defer { files.remove() }
        let root = try files.again(Workbook(), isStale: true).package.xml(of: PartName("/xl/workbook.xml"))
        #expect(root?.first("calcPr")?["fullCalcOnLoad"] == "1")
    }

    @Test func refusesOtherFiles() throws {
        let files = try TestBook()
        defer { files.remove() }
        let file = files.folder.appending(path: "a.xlsx")
        try Data("not a workbook".utf8).write(to: file)
        #expect(throws: OfficeError.self) { try Workbook(file) }
        let damaged = try files.file([("One", "<sheetData><row r=\"0\"><c r=\"A0\"/></row></sheetData>")])
        #expect(throws: OfficeError.damaged) { try Workbook(damaged) }
    }

    @Test func readsUnusualCells() throws {
        let files = try TestBook()
        defer { files.remove() }
        // No places, in the wrong order, twice, and values that are none.
        let xml = """
            <sheetData><row><c><v>1</v></c><c><v>2</v></c></row><row r="5"><c r="C5"><v>3</v></c><c r="A5"><v>1</v></c>\
            <c r="C5"><v>4</v></c><c r="D5" t="s"><v>99</v></c><c r="E5" t="d"><v>2027-02-01T12:00:00Z</v></c>\
            <c r="F5"><v>nan</v></c></row></sheetData>
            """
        let book = try Workbook(files.file([("One", xml)]))
        #expect(book["A1"] == .number(1) && book["B1"] == .number(2))
        #expect(book["A5"] == .number(1) && book["C5"] == .number(4) && book["D5"] == .empty)
        #expect(book["E5"] == .number(46_419.5) && book["F5"] == .empty)
    }
}
