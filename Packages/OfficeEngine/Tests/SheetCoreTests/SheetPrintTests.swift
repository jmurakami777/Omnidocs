#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import FormulaCore
import OOXMLCore
@testable import SheetCore
import Testing

struct SheetPrintTests {
    /// Columns of 100 points, rows of 20.
    private let columns = SheetAxis(count: 100, standard: 100, sizes: [])
    private let rows = SheetAxis(count: 10_000, standard: 20, sizes: [])

    private func area(_ name: String) throws -> CellRange { try #require(CellRange(name)) }

    private func plan(_ setup: SheetPrintSetup, _ used: String) throws -> SheetPrintPlan {
        try SheetPrintPlan(setup, used: area(used), columns: columns, rows: rows)
    }

    @Test func smallTableStaysAsItIs() throws {
        let plan = try plan(SheetPrintSetup(), "A1:D10")
        #expect(plan.pages.map(\.cells.name) == ["A1:D10"] && plan.pages[0].scale == 1)
        #expect(plan.paper.width < plan.paper.height)
    }

    /// 841.9 points minus the margins give room for seven columns.
    @Test func wideTableTurnsThePaper() throws {
        let plan = try plan(SheetPrintSetup(), "A1:H10")
        #expect(plan.paper.width > plan.paper.height && plan.pages.count == 1)
        #expect(plan.pages[0].scale < 1 && plan.pages[0].scale > 0.9)
        // Too wide even for small letters.
        #expect(try self.plan(SheetPrintSetup(), "A1:Z10").pages.count == 2)
    }

    @Test func titlesComeBackAndBreaksCount() throws {
        var setup = SheetPrintSetup()
        setup.size = .scale(1)
        setup.titleRows = 0...0
        setup.rowBreaks = [50]
        let pages = try plan(setup, "A1:D80").pages
        // 733.9 points: 36 rows on the first page, 35 beside the title.
        #expect(pages.map(\.cells.rows) == [0...35, 36...49, 50...79])
        #expect(pages.map(\.titleRows) == [nil, 0...0, 0...0])
    }

    @Test func fitsOntoSoManyPages() throws {
        var setup = SheetPrintSetup()
        setup.size = .pages(across: 1, down: nil)
        let pages = try plan(setup, "A1:J200").pages
        #expect(Set(pages.map(\.cells.columns)) == [0...9] && pages.count > 1)
        setup.size = .pages(across: 1, down: 1)
        #expect(try plan(setup, "A1:J200").pages.count == 1)
    }

    @Test func hiddenRowsMakeNoPage() throws {
        let axis = SheetAxis(count: 100, standard: 20, sizes: [(5...99, 0)])
        let plan = try SheetPrintPlan(SheetPrintSetup(), used: area("A1:A100"), columns: columns, rows: axis)
        #expect(plan.pages.count == 1)
        let none = try SheetPrintPlan(SheetPrintSetup(), used: nil, columns: columns, rows: rows)
        #expect(none.pages.isEmpty)
        var large = SheetPrintSetup()
        large.size = .scale(4)
        #expect(throws: OfficeError.tooLarge) { try self.plan(large, "A1:CV10000") }
    }

    @Test func readsWhatTheAuthorHasSet() throws {
        let files = try TestBook()
        defer { files.remove() }
        let xml = """
            <sheetPr><pageSetUpPr fitToPage="1"/></sheetPr><sheetData/><printOptions horizontalCentered="1"/>\
            <pageMargins left="1" right="0.5" top="0.75" bottom="0.75" header="0.3" footer="0.3"/>\
            <pageSetup paperSize="8" orientation="landscape" fitToHeight="0"/>\
            <rowBreaks count="1"><brk id="12" max="16383" man="1"/></rowBreaks>
            """
        let names = """
            <definedNames><definedName name="_xlnm.Print_Area" localSheetId="0">'Býujet, 2027'!$A$1:$C$9,\
            'Býujet, 2027'!$E:$F</definedName><definedName name="_xlnm.Print_Titles" localSheetId="0">\
            'Býujet, 2027'!$A:$A,'Býujet, 2027'!$1:$2</definedName></definedNames>
            """
        let book = try Workbook(files.file([("Býujet, 2027", xml)], names: names)), setup = book.printSetup(of: 1)
        #expect(setup.size == .pages(across: 1, down: nil) && setup.isLandscape && setup.isCentered)
        #expect(setup.paper == CGSize(width: 1_190.6, height: 841.9) && setup.rowBreaks == [12])
        #expect(setup.margins.left == 72 && setup.margins.right == 36)
        #expect(setup.areas.map(\.name) == ["A1:C9", "E:F"])
        #expect(setup.titleRows == 0...1 && setup.titleColumns == 0...0)
    }
}
