import Foundation
import FormulaCore
import Testing
@testable import SheetCore

struct WorkbookEngineTests {
    @Test func calculatesAndGoesBack() async throws {
        let engine = WorkbookEngine(try Workbook.with(["A1": "2", "B1": "=A1*3"]))
        #expect(await engine.state.book["B1"] == .number(6))
        let changed = try await engine.change("Typing") { try $0.type("5", into: cell("A1"), of: 1) }.state
        #expect(changed.book["B1"] == .number(15) && changed.undoTitle == "Typing" && changed.redoTitle == nil)
        let before = await engine.undo()
        #expect(before.book["B1"] == .number(6) && before.undoTitle == nil && before.redoTitle == "Typing")
        #expect(await engine.redo().book["B1"] == .number(15))
        // The formulas still know each other.
        let last = try await engine.change("Typing") { try $0.type("1", into: cell("A1"), of: 1) }.state
        #expect(last.book["B1"] == .number(3))
    }

    @Test func changesNothingWhenAnEditFails() async throws {
        let engine = WorkbookEngine(try Workbook.with(["A1": "2"]))
        await #expect(throws: SheetProblem.formula) {
            try await engine.change("Typing") { book in
                try book.type("3", into: cell("A1"), of: 1)
                try book.type("=(", into: cell("A2"), of: 1)
            }
        }
        let state = await engine.state
        #expect(state.book["A1"] == .number(2) && state.undoTitle == nil)
    }

    @Test func followsRowsAndSheets() async throws {
        let engine = WorkbookEngine(try Workbook.with(["A1": "1", "A2": "2", "B1": "=SUM(A1:A2)"]))
        _ = try await engine.change("Rows") { try $0.insert(.rows, at: 1, count: 1, in: 1) }
        let filled = try await engine.change("Typing") { try $0.type("10", into: cell("A2"), of: 1) }.state
        #expect(filled.book["B1"] == .number(13))
        _ = try await engine.change("Name") { try $0.rename(1, to: "Täze") }
        let sheet = try await engine.change("Sheet") { book in
            let id = book.addSheet(named: "Iki")
            try book.type("=Täze!B1*2", into: cell("A1"), of: id)
        }.state
        #expect(sheet.book["A1", sheet: 1] == .number(26))
    }

    @Test func hiddenRowsCountForSubtotal() async throws {
        let engine = WorkbookEngine(try Workbook.with([
            "A1": "San", "A2": "1", "A3": "2", "A4": "4", "C1": "=SUBTOTAL(9,A2:A4)", "C2": "=SUBTOTAL(109,A2:A4)",
        ]))
        let hidden = try await engine.change("Hide") { try $0.setHeight(0, ofRows: 1...1, of: 1) }.state
        #expect(hidden.book["C1"] == .number(7) && hidden.book["C2"] == .number(6))
        let filtered = try await engine.change("Filter") { book in
            try book.show(rows: 1...1, of: 1)
            try book.startFilter(range("A1:A4"), in: 1)
            if let filter = book.sheets[0].filters.first {
                try book.setFilter(.texts(["4"], blanks: false), column: 0, of: filter, in: 1)
            }
        }.state
        #expect(filtered.book["C1"] == .number(4) && filtered.book["C2"] == .number(4))
    }

    @Test func marksWhatItCannotCalculate() async throws {
        let files = try TestBook()
        defer { files.remove() }
        let xml = """
            <sheetData><row r="1"><c r="A1"><v>1</v></c><c r="B1"><f>OFFSET(A1,0,0)</f><v>1</v></c>\
            <c r="C1"><f>B1+1</f></c></row></sheetData>
            """
        let engine = WorkbookEngine(try Workbook(files.file([("One", xml)])))
        let opened = await engine.state
        #expect(opened.book["C1"] == .number(2) && opened.stale.isEmpty)
        let changed = try await engine.change("Typing") { try $0.type("5", into: cell("A1"), of: 1) }.state
        #expect(changed.stale.map(\.cell.name) == ["B1"] && changed.book["B1"] == .number(1))
        #expect(await engine.undo().stale.isEmpty)
        let unknown = try await engine.change("Typing") { try $0.type("=FOO(1)", into: cell("A1"), of: 1) }.state
        #expect(unknown.book["A1"] == .error(.name))
    }

    @Test func aCircleGetsAMark() async throws {
        let engine = WorkbookEngine(Workbook())
        let state = try await engine.change("Typing") { try $0.type("=A1+1", into: cell("A1"), of: 1) }.state
        #expect(state.circular.count == 1 && state.book["A1"] == .number(0))
        #expect(try await engine.change("Typing") { try $0.type("1", into: cell("A1"), of: 1) }.state.circular.isEmpty)
    }

    /// Many cells, as in the files of an office.
    @Test func isQuickWithManyCells() async throws {
        var book = Workbook()
        let texts = (0..<20_000).map { row in ["\(row)", "Setir \(row)", "\(row * 2)"] }
        try book.paste(texts: texts, at: cell("A1"), of: 1)
        try book.type("=SUM(A:A)", into: cell("E1"), of: 1)
        try book.type("=A1*2", into: cell("D1"), of: 1)
        try book.fill(from: range("D1"), to: range("D1:D20000"), of: 1)
        let clock = ContinuousClock(), files = try TestBook()
        defer { files.remove() }
        let engine = WorkbookEngine(book), file = files.folder.appending(path: "large.xlsx")
        let typing = try await clock.measure {
            _ = try await engine.change("Typing") { try $0.type("7", into: cell("A1"), of: 1) }
        }
        let writing = try await clock.measure { try await engine.write(to: file) }
        var count = 0
        let reading = try clock.measure { count = try Workbook(file).count }
        #expect(count == 80_001)
        #expect(await engine.state.book["E1"] == .number(199_990_007))
        print("80,000 cells: typing \(typing), writing \(writing), reading \(reading)")
    }
}
