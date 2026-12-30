import Foundation
import FormulaCore
import OOXMLCore
@testable import SheetCore
import Testing

/// Excel has saved this file in its strict format, with other names and with dates as text.
struct StrictBookTests {
    @Test func readsAndKeepsTheFormat() throws {
        let test = try TestBook()
        defer { test.remove() }
        let url = try #require(Bundle.module.url(forResource: "Files/strict", withExtension: "xlsx"))
        var book = try Workbook(url)
        let sheet = book.sheets[0], date = try #require(CellPosition("C2")), sum = try #require(CellPosition("F2"))
        #expect(sheet.grid[date]?.value == .number(46_419), "1 February 2027")
        #expect(sheet.grid[sum]?.value == .number(360) && sheet.grid[sum]?.formula?.text == "D2*E2")
        try book.type("05.03.2027", into: date, of: sheet.id)
        let again = try test.again(book)
        #expect(again.book.sheets[0].grid[date]?.value == .number(46_451))
        #expect(again.book.sheets[0].grid[CellPosition(row: 2, column: 2)]?.value == .number(46_423))
        #expect(again.book.sheets.count == book.sheets.count)
        let main = try #require(try again.package.xml(of: again.package.mainPart().name))
        #expect(main["xmlns"] == "http://purl.oclc.org/ooxml/spreadsheetml/main")
    }
}
