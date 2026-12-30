import Foundation
import FormulaCore
import Testing
@testable import SheetCore

struct EditingTests {
    @Test(arguments: [
        ("12", CellValue.number(12), "12"), ("-1,234.5", .number(-1234.5), "-1234.5"), ("Söz", .text("Söz"), "Söz"),
        ("'007", .text("007"), "'007"), ("true", .bool(true), "TRUE"), ("#n/a", .error(.missing), "#N/A"),
        ("5%", .number(0.05), "5%"), ("01.02.2027", .number(46_419), "01.02.2027"), ("'=A1", .text("=A1"), "'=A1"),
        ("=", .text("="), "="), ("", .empty, ""),
    ])
    func understandsWhatSomebodyTypes(_ typed: String, _ value: CellValue, _ shown: String) throws {
        let book = try Workbook.with(["A1": typed])
        #expect(book["A1"] == value)
        #expect(book.typed(cell("A1"), of: 1) == shown)
    }

    @Test func followsTheFormatOfTheCell() throws {
        var book = Workbook()
        try book.change(look: .format("@"), in: [range("A1")], of: 1)
        try book.type("0012", into: cell("A1"), of: 1)
        try book.change(look: .format("0%"), in: [range("A2")], of: 1)
        try book.type("7", into: cell("A2"), of: 1)
        #expect(book["A1"] == .text("0012") && book["A2"] == .number(0.07))
    }

    @Test func refusesFormulasWithMistakes() throws {
        var book = Workbook()
        #expect(throws: SheetProblem.formula) { try book.type("=SUM(1", into: cell("A1"), of: 1) }
        #expect(throws: SheetProblem.function("LAMBDA")) { try book.type("=LAMBDA(x,x)", into: cell("A1"), of: 1) }
        #expect(book["A1"] == .empty)
    }

    @Test func changesLooks() throws {
        var book = try Workbook.with(["B2": "1"])
        try book.change(look: .bold(true), in: [range("B2:C3")], of: 1)
        try book.change(look: .fill(.rgb(0xFF0000)), in: [range("B:B")], of: 1)
        try book.change(look: .italic(true), in: [range("3:3")], of: 1)
        #expect(book.look("B2").isBold && book.look("B2").fill == .rgb(0xFF0000))
        #expect(book.look("C3").isBold && book.look("C3").isItalic && !book.look("C2").isItalic)
        #expect(book.look("B900").fill == .rgb(0xFF0000) && book.look("Z3").isItalic)
        let count = book.styles.looks.count
        try book.change(look: .bold(false), in: [range("B2")], of: 1)
        try book.change(look: .bold(true), in: [range("B2")], of: 1)
        #expect(book.styles.looks.count <= count + 1)
        try book.clear(.look, in: [range("B2:C3")], of: 1)
        #expect(!book.look("B2").isBold && book["B2"] == .number(1))
    }

    @Test func drawsLines() throws {
        var book = Workbook()
        try book.setLines(.outline, in: [range("B2:C3")], of: 1)
        #expect(Set(book.look("B2").lines.keys) == [.left, .top])
        #expect(Set(book.look("C3").lines.keys) == [.right, .bottom])
        try book.setLines(.all, in: [range("B2:C3")], of: 1)
        #expect(book.look("B3").lines.count == 4)
        try book.setLines(.none, in: [range("C2:C3")], of: 1)
        #expect(book.look("C2").lines.isEmpty && Set(book.look("B2").lines.keys) == [.left, .top, .bottom])
    }

    @Test func mergesCells() throws {
        var book = try Workbook.with(["B1": "Bir", "B2": "Iki"])
        try book.merge(range("A1:B2"), of: 1)
        #expect(book["A1"] == .text("Bir") && book["B2"] == .empty && book.sheets[0].merges == [range("A1:B2")])
        try book.type("Üç", into: cell("B2"), of: 1)
        #expect(book["A1"] == .text("Üç"))
        try book.separate([range("B2")], of: 1)
        #expect(book.sheets[0].merges.isEmpty)
    }

    @Test func changesSizes() throws {
        var book = Workbook()
        try book.setWidth(100, ofColumns: 1...3, of: 1)
        try book.setWidth(50, ofColumns: 2...2, of: 1)
        try book.setWidth(0, ofColumns: 3...4, of: 1)
        let runs = book.sheets[0].columnRuns
        #expect(runs.map(\.columns) == [1...1, 2...2, 3...3, 4...4])
        #expect(runs.map(\.isHidden) == [false, false, true, true])
        #expect(abs(runs[0].width - 100) < 1 && abs(runs[1].width - 50) < 1)
        try book.show(columns: 0...9, of: 1)
        #expect(book.sheets[0].columnRuns.allSatisfy { !$0.isHidden })
        try book.setHeight(40, ofRows: 5...6, of: 1)
        try book.freeze(rows: 2, columns: 1, of: 1)
        #expect(book.sheets[0].grid[row: 6].flatMap { book.sheets[0].height(of: $0) } == 40)
        #expect(book.sheets[0].frozen == (2, 1))
    }

    /// Cells that only touch at a corner belong to it too, as in Excel.
    @Test func findsTheAreaOfAList() throws {
        var book = try Workbook.with(["B2": "1", "C3": "2", "D2": "3", "D5": "4", "F2": "5"])
        #expect(book.area(around: cell("B2"), of: 1) == range("B2:D3"))
        #expect(book.area(around: cell("F2"), of: 1) == range("F2:F2"))
        for row in 0..<3_000 { try book.type("1", into: CellPosition(row: row, column: 7), of: 1) }
        #expect(book.area(around: CellPosition(row: 1_500, column: 7), of: 1) == range("H1:H3000"))
    }

    @Test func sorts() throws {
        var book = try Workbook.with([
            "A1": "At", "B1": "San", "C1": "Iki esse", "A2": "Çary", "B2": "3", "C2": "=B2*2", "A3": "Aman", "B3": "1",
            "C3": "=B3*2", "A4": "Bagt", "A5": "Durdy", "B5": "2", "C5": "=B5*2",
        ])
        #expect(book.area(around: cell("B3"), of: 1) == range("A1:C5") && book.hasTitles(range("A1:C5"), of: 1))
        try book.sort(range("A1:C5"), by: [Workbook.SortKey(column: 1)], hasTitles: true, of: 1)
        #expect(["A1", "A2", "A3", "A4", "A5"].map { book[$0] }
            == ["At", "Aman", "Durdy", "Çary", "Bagt"].map { CellValue.text($0) })
        #expect(["C2", "C3", "C4"].map { book.formula($0) } == ["B2*2", "B3*2", "B4*2"])
        try book.sort(range("A1:C5"), by: [Workbook.SortKey(column: 1, isDescending: true)], hasTitles: true, of: 1)
        #expect(book["A2"] == .text("Çary") && book["A5"] == .text("Bagt"))
        try book.merge(range("A2:B2"), of: 1)
        #expect(throws: SheetProblem.mergedCells) {
            try book.sort(range("A1:C5"), by: [Workbook.SortKey(column: 1)], hasTitles: true, of: 1)
        }
    }

    @Test func filters() throws {
        var book = try Workbook.with([
            "A1": "Ýurt", "A2": "Koreýa", "A3": "Ýaponiýa", "A4": "Koreýa", "B4": "5", "B2": "1",
        ])
        try book.startFilter(range("A1:B5"), in: 1)
        var filter = try #require(book.sheets[0].filters.first)
        let texts = book.filterTexts(column: 0, of: filter, in: 1)
        #expect(texts.texts == ["Koreýa", "Ýaponiýa"] && texts.hasBlanks)
        try book.setFilter(.texts(["Koreýa"], blanks: false), column: 0, of: filter, in: 1)
        func hidden() -> [Int] { (0...5).filter { book.sheets[0].isHidden(row: $0) } }
        #expect(hidden() == [2, 4])
        filter = try #require(book.sheets[0].filters.first)
        let tests = [SheetFilter.Condition.Test(.greaterThan, "2")]
        try book.setFilter(.tests(tests, needsAll: false), column: 1, of: filter, in: 1)
        #expect(hidden() == [1, 2, 4])
        let files = try TestBook()
        defer { files.remove() }
        let again = try files.again(book).book
        #expect(again.sheets[0].filters.first?.conditions.count == 2 && again.sheets[0].isHidden(row: 1))
        try book.endFilter(in: 1)
        #expect(hidden().isEmpty && book.sheets[0].filters.isEmpty)
    }

    @Test func findsAndReplaces() throws {
        var book = try Workbook.with(["A1": "Aşgabat şäheri", "B2": "=LEN(\"AŞGABAT\")", "C3": "12", "D4": "Mary"])
        #expect(try book.find("aşgabat", in: 1) == [cell("A1")])
        var options = Workbook.SearchOptions()
        options.searchesFormulas = true
        #expect(try book.find("aşgabat", options, in: 1).count == 2)
        #expect(try book.replace("2", with: "3", in: [cell("C3"), cell("D4")], of: 1) == 1)
        #expect(book["C3"] == .number(13))
    }

    @Test func refusesChangesOfProtectedSheets() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try Workbook(files.file([("One", "<sheetData/><sheetProtection sheet=\"1\"/>")]))
        #expect(throws: SheetProblem.protected) { try book.type("1", into: cell("A1"), of: 1) }
        #expect(throws: SheetProblem.protected) { try book.insert(.rows, at: 0, count: 1, in: 1) }
    }
}
