import FormulaCore
@testable import SheetCore
import Testing

struct RowFittingTests {
    /// Ten letters in 50 points, and lines 1.4 times as high as the letters.
    private let height: TextHeight = { text, look, width in
        let lines = width.map { (Double(text.count) * 5 / $0).rounded(.up) } ?? 1
        return max(lines, 1) * look.fontSize * 1.4
    }

    @Test func growsAndShrinksWithTheText() throws {
        var book = try Workbook.with(["A1": "Täze Aşgabat şäheri barada maglumat", "A2": "b", "A3": "c"])
        try book.change(look: .wraps(true), in: [range("A1")], of: 1)
        book.fit(rows: 0...2, of: 1, height)
        #expect(book.sheets[0].rowAxis().size(of: 0) == 64 && book.sheets[0].rowAxis().size(of: 1) == 15)
        try book.type("a", into: cell("A1"), of: 1)
        try book.change(look: .fontSize(20), in: [range("A2")], of: 1)
        try book.setHeight(33, ofRows: 2...2, of: 1)
        try book.change(look: .fontSize(20), in: [range("A3")], of: 1)
        book.fit(rows: 0...2, of: 1, height)
        let axis = book.sheets[0].rowAxis()
        #expect([0, 1, 2].map(axis.size(of:)) == [18, 30, 33])
    }

    @Test func leavesFilesOfExcelAlone() throws {
        var book = try Workbook.with(["A1": "a", "A2": "b"])
        try book.change(look: .fontSize(30), in: [range("A1")], of: 1)
        var known = book
        book.fitUnknownRows(height)
        #expect(book.sheets[0].rowAxis().size(of: 0) == 44)
        try known.setHeight(20, ofRows: 1...1, isFixed: false, of: 1)
        known.fitUnknownRows(height)
        #expect(known.sheets[0].rowAxis().size(of: 0) == 15)
    }

    @Test func addsUpWhatIsChosen() throws {
        var book = try Workbook.with(["A1": "San", "A2": "1.5", "A3": "3", "A4": "5", "B2": "9"])
        var summary = try book.summary(of: range("A1:A4"), in: 1)
        #expect(summary.count == 4 && summary.numbers == 3 && summary.sum == 9.5)
        #expect(summary.smallest == 1.5 && summary.largest == 5 && summary.average == 9.5 / 3)
        try book.setHeight(0, ofRows: 3...3, of: 1)
        summary = try book.summary(of: range("A1:B4"), in: 1)
        #expect(summary.sum == 13.5 && summary.count == 4)
    }

    @Test func jumpsToTheEdges() throws {
        let book = try Workbook.with(["B2": "1", "B3": "2", "B4": "3", "B7": "4", "E2": "5"])
        func edge(_ name: String, _ direction: Workbook.Direction) -> String {
            book.edge(from: cell(name), direction, in: 1).name
        }
        #expect(edge("B2", .down) == "B4" && edge("B4", .down) == "B7" && edge("B7", .down) == "B1048576")
        #expect(["B7", "B4", "B2", "B1"].map { edge($0, .up) } == ["B4", "B2", "B1", "B1"])
        #expect(edge("B2", .right) == "E2" && edge("E2", .right) == "XFD2" && edge("XFD2", .left) == "E2")
        #expect(edge("B1048576", .up) == "B7")
    }

    @Test func findsThePlaceForASum() throws {
        let book = try Workbook.with(["A1": "San", "A2": "1", "A3": "2", "B2": "4", "C2": "5"])
        func place(_ name: String) -> String? {
            book.placeForSum(of: range(name), in: 1).map { "\($0.numbers.name) \($0.target.name)" }
        }
        #expect(place("A4") == "A2:A3 A4" && place("D2") == "A2:C2 D2" && place("F9") == nil)
        #expect(place("B2:B3") == "B2:B3 B4" && place("A:A") == "A1:A3 A4")
    }

    @Test func repeatsCells() throws {
        var book = try Workbook.with(["A1": "2", "B1": "=A1*2", "A2": "3", "A3": "4"])
        try book.copy(range("B1"), to: range("B1:B3"), of: 1)
        #expect(book.formula("B3") == "A3*2")
    }

    @Test func readsCopiedCells() {
        #expect(CSVReader.copied("a\tb\r\n\"c\nd\"\t\r\n") == [["a", "b"], ["c\nd", ""]])
    }
}
