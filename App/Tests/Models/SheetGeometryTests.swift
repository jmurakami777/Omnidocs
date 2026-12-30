import Foundation
import FormulaCore
import SheetCore
import Testing
@testable import OmniDocs

struct SheetGeometryTests {
    /// Columns of 48 and rows of 15 points.
    private func geometry(_ change: (inout Workbook) throws -> Void = { _ in }) throws -> SheetGeometry {
        var book = Workbook()
        try book.type("1", into: cell("B2"), of: 1)
        try change(&book)
        let sheet = book.sheets[0]
        var geometry = SheetGeometry(columns: sheet.columnAxis, rows: sheet.rowAxis, frozen: sheet.frozen)
        geometry.size = CGSize(width: 334, height: 326)
        return geometry
    }

    @Test func findsCells() throws {
        var geometry = try geometry()
        #expect(geometry.origin == CGPoint(x: 34, y: 26))
        #expect(geometry.place(at: CGPoint(x: 5, y: 5)) == .all)
        #expect(geometry.place(at: CGPoint(x: 34 + 60, y: 26 + 20)) == .cell(cell("B2")))
        #expect(geometry.place(at: CGPoint(x: 34 + 72, y: 5)) == .column(1))
        #expect(geometry.place(at: CGPoint(x: 34 + 94, y: 5)) == .columnEdge(1))
        #expect(geometry.place(at: CGPoint(x: 34 + 98, y: 5)) == .columnEdge(1))
        #expect(geometry.place(at: CGPoint(x: 5, y: 26 + 22)) == .row(1))
        #expect(geometry.place(at: CGPoint(x: 5, y: 26 + 29)) == .rowEdge(1))
        geometry.zoom = 2
        geometry.offset = CGPoint(x: 96, y: 300)
        #expect(geometry.place(at: CGPoint(x: 34 + 10, y: 26 + 10)) == .cell(cell("B11")))
        #expect(geometry.frame(of: area("B11")) == CGRect(x: 34, y: 26, width: 96, height: 30))
        #expect(geometry.frame(of: area("A1")) == nil)
    }

    @Test func keepsFrozenCells() throws {
        var geometry = try geometry { try $0.freeze(rows: 2, columns: 1, of: 1) }
        geometry.offset = CGPoint(x: 100, y: 150)
        #expect(geometry.place(at: CGPoint(x: 40, y: 30)) == .cell(cell("A1")))
        #expect(geometry.place(at: CGPoint(x: 34 + 48 + 1, y: 26 + 30 + 1)) == .cell(cell("D13")))
        #expect(geometry.cells(in: .top) == CellRange(rows: 0...1, columns: 3...8))
        #expect(geometry.frame(of: area("A1:Z1")) == CGRect(x: 34, y: 26, width: 300, height: 15))
        #expect(geometry.offset(toShow: cell("A1")) == geometry.offset)
        #expect(geometry.offset(toShow: cell("B3")) == .zero)
        // On a very small screen nothing would be left to scroll.
        geometry.size = CGSize(width: 150, height: 120)
        #expect(geometry.frozenSize == .zero && geometry.cells(in: .corner) == nil)
    }

    @Test func scrollsOnlyAsFarAsNeeded() throws {
        var geometry = try geometry()
        #expect(geometry.offset(toShow: cell("A20")) == .zero)
        #expect(geometry.offset(toShow: cell("A21")) == CGPoint(x: 0, y: 15))
        #expect(geometry.offset(toShow: cell("H1")).x == 84.0)
        geometry.offset = CGPoint(x: 480, y: 0)
        #expect(geometry.offset(toShow: cell("B1")).x == 48)
        let content = geometry.content(for: (rows: 10, columns: 3), area("A1"))
        #expect(content == CGSize(width: 34 + 39 * 48, height: 26 + 100 * 15))
        let end = geometry.content(for: (rows: 10, columns: 3), area("XFD1048576"))
        #expect(end == CGSize(width: 34 + 16_384 * 48, height: 26 + 1_048_576 * 15))
    }

    @Test func dividesTheScreenIntoTiles() throws {
        var geometry = try geometry()
        #expect(geometry.tiles(in: .body).map { [$0.column, $0.row] } == [[0, 0], [1, 0], [0, 1], [1, 1]])
        geometry.offset = CGPoint(x: 0, y: 1_048_576 * 15 - 300)
        #expect(geometry.tiles(in: .body, margin: 1).map(\.row).max() == 61_439)
        #expect(geometry.headerWidth == 70)
        #expect(geometry.tiles(in: .top).isEmpty)
    }

    // MARK: Selection

    @Test func returnGoesThroughAnArea() throws {
        var book = Workbook()
        try book.type("1", into: cell("A1"), of: 1)
        try book.setHeight(0, ofRows: 1...1, of: 1)
        let sheet = book.sheets[0], columns = sheet.columnAxis, rows = sheet.rowAxis
        var selection = SheetSelection(area("A1:B3"), in: sheet), cells: [String] = []
        for _ in 0..<4 {
            selection = selection.advanced(.down, in: sheet, columns, rows)
            cells.append(selection.active.name)
        }
        #expect(cells == ["A3", "B1", "B3", "A1"] && selection.range == area("A1:B3"))
        #expect(selection.advanced(.left, in: sheet, columns, rows).active == cell("B3"))
        #expect(SheetSelection(cell("A1"), in: sheet).advanced(.down, in: sheet, columns, rows).title == "A3")
        #expect(SheetSelection(cell("A1"), in: sheet).moved(.up, in: sheet, columns, rows).title == "A1")
    }

    // MARK: Texts

    private func plan(_ range: String, _ change: (inout Workbook) throws -> Void) async throws -> SheetCellPlan {
        var book = Workbook()
        try change(&book)
        let shown = ShownSheet(await WorkbookEngine(book).state, id: 1)
        return SheetCellPlan(area(range), of: shown, width: Self.width)
    }

    /// Each letter is 6 points wide.
    private static func width(_ text: String, _: CellLook) -> Double { Double(text.count) * 6 }

    @Test func longTextsUseEmptyCells() async throws {
        let plan = try await plan("A1:F3") { book in
            try book.type("Türkmenistanyň paýtagty", into: cell("A1"), of: 1)
            try book.type("Türkmenistanyň paýtagty", into: cell("A2"), of: 1)
            try book.type("1", into: cell("B2"), of: 1)
            try book.type("Türkmenistanyň", into: cell("C3"), of: 1)
            try book.change(look: .horizontal(.right), in: [area("C3")], of: 1)
        }
        let rooms = plan.pieces.map { [$0.room.x, $0.room.width] }
        #expect(rooms == [[0, 144], [0, 48], [48, 48], [48, 96]])
        #expect(plan.pieces.map(\.side) == [.left, .left, .right, .right])
    }

    @Test func longTextsReachIntoTheNextPart() async throws {
        let change: (inout Workbook) throws -> Void = { book in
            try book.type("Türkmenistanyň paýtagty", into: cell("A1"), of: 1)
            try book.type("123", into: cell("A2"), of: 1)
        }
        let near = try await plan("C1:F3", change), far = try await plan("D1:F3", change)
        #expect(near.pieces.map(\.cell) == [cell("A1")] && far.pieces.isEmpty)
    }

    @Test func paperHasRoomForLongTexts() async throws {
        var book = Workbook()
        // Three columns of 48 points.
        try book.type("Türkmenistanyň paýtagty", into: cell("B2"), of: 1)
        let short = ShownSheet(await WorkbookEngine(book).state, id: 1)
        #expect(try SheetCellPlan.withLongTexts(area("A1:B2"), of: short, width: Self.width) == area("A1:D2"))
        // Far below, and the cell beside it is full.
        try book.type("Türkmenistanyň paýtagty Aşgabat", into: cell("C1200"), of: 1)
        try book.type("1", into: cell("E1200"), of: 1)
        let long = ShownSheet(await WorkbookEngine(book).state, id: 1)
        #expect(try SheetCellPlan.withLongTexts(area("A1:C1200"), of: long, width: Self.width) == area("A1:D1200"))
        #expect(try SheetCellPlan.withLongTexts(area("A1:E1200"), of: long, width: Self.width) == area("A1:E1200"))
    }

    @Test func numbersAreNeverCut() async throws {
        let plan = try await plan("A1:F9") { book in
            try book.type("=1/3", into: cell("A1"), of: 1)
            try book.type("1234567890123", into: cell("A2"), of: 1)
            try book.type("1234567.89", into: cell("A3"), of: 1)
            try book.type("0.0000123456", into: cell("A4"), of: 1)
            try book.change(look: .format("[Red]#,##0.00"), in: [area("A3")], of: 1)
            try book.type("5", into: cell("A5"), of: 1)
            try book.change(look: .format("[Red]0"), in: [area("A5")], of: 1)
        }
        #expect(plan.pieces.map(\.text) == ["0.33333", "1.2E+12", "#######", "1.2E-05", "5"])
        #expect(plan.pieces.last?.color == 0xFF0000)
    }

    @Test func showsMergedCellsAsOne() async throws {
        let plan = try await plan("B2:C3") { book in
            try book.type("Söz", into: cell("A1"), of: 1)
            try book.merge(area("A1:C2"), of: 1)
            try book.change(look: .fill(.rgb(0xFF00FF)), in: [area("A1:C2")], of: 1)
            try book.change(look: .fill(.rgb(0x00FF00)), in: [area("3:3")], of: 1)
        }
        #expect(plan.pieces.map(\.box) == [SheetBox(x: 0, y: 0, width: 144, height: 30)])
        #expect(plan.mergedBoxes == plan.pieces.map(\.box))
        #expect(plan.fills.filter { $0.color == 0xFF00FF }.count == 1)
        #expect(plan.fills.filter { $0.color == 0x00FF00 }.map(\.box.x) == [48, 96])
    }
}

struct SheetMentionTests {
    @Test func givesTheSameCellsTheSameColor() throws {
        var book = Workbook(sheetName: "Býujet")
        let other = book.addSheet(named: "Делегация")
        let here = try #require(book.sheet(1)), there = try #require(book.sheet(other))
        var edit = SheetEdit(sheet: 1, cell: cell("A9"), text: "=A1+$A$1+B2:C3+'Делегация'!A1+")
        let mentions = edit.mentions(on: here)
        #expect(mentions.map(\.color) == [0, 0, 1, 2] && mentions.map(\.isHere) == [true, true, true, false])
        #expect(mentions.map(\.range) == [area("A1"), area("A1"), area("B2:C3"), area("A1")])
        #expect(edit.mentions(on: there).map(\.isHere) == [false, false, false, true])
        let isPointed = edit.point(to: area("D4"), of: here)
        #expect(isPointed && edit.mentions(on: here).last?.isPointed == true)
    }
}
