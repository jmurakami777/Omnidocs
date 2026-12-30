import Foundation
import FormulaCore
import Testing
@testable import SheetCore

struct CSVTests {
    @Test(arguments: [
        ("a,b\n1,2\n", CSVWriter.Separator.comma, false, "\n"), ("a;b\r\n1,5;2\r\n", .semicolon, true, "\r\n"),
        ("a\tb, c\n1.5\t2\n", .tab, false, "\n"), ("sep=;\r\na,b,c;d\r\n", .semicolon, false, "\r\n"),
        ("\"a;b\",c\n\"d;e\",f\n", .comma, false, "\n"), ("Söz\nIki\n", .comma, false, "\n"),
    ])
    func guessesTheForm(_ text: String, _ separator: CSVWriter.Separator, _ comma: Bool, _ end: String) {
        let form = CSVForm(of: text)
        #expect(form.separator == separator && form.hasDecimalComma == comma && form.lineEnd == end && !form.hasMark)
    }

    @Test func readsFields() {
        let text = "a,\"b \"\"c\"\"\",\"d\ne\"\r\n,,\r\n\r\nx,"
        #expect(CSVReader.rows(text, .comma) == [["a", "b \"c\"", "d\ne"], ["", "", ""], [""], ["x", ""]])
    }

    @Test func keepsWhatIsNoNumber() throws {
        let text = "007,12,1.50,\"1,234\",1-2,2027-02-01,01.02.2027,4111111111111111,1e5,-3,+5,Şäher,3/4\n"
        let book = try CSVReader.workbook(text, CSVForm(of: text), sheetName: "Sanaw")
        #expect(book["A1"] == .text("007") && book["B1"] == .number(12) && book["C1"] == .number(1.5))
        #expect(book["D1"] == .number(1234) && book["E1"] == .text("1-2") && book["F1"] == .number(46_419))
        #expect(book["G1"] == .number(46_419) && book["H1"] == .text("4111111111111111"))
        #expect(book["I1"] == .text("1e5") && book["J1"] == .number(-3) && book["K1"] == .text("+5"))
        #expect(book["L1"] == .text("Şäher") && book["M1"] == .text("3/4"))
        #expect(book.sheets[0].grid[cell("C1")].map(book.shown) == "1.50")
    }

    @Test(arguments: [
        "007;1,50;01.02.2027\n;;Söz\n\n\"a;b\";-3;한국어\n", "a,\"b, c\"\r\n2027-02-01,1.500\r\n", "\u{FEFF}x\ty\n1\t2\n",
    ])
    func savesTheSameAgain(_ text: String) throws {
        let form = CSVForm(of: text), book = try CSVReader.workbook(text, form, sheetName: "Sanaw")
        #expect(String(decoding: try book.csv(of: 1, form), as: UTF8.self) == text)
    }

    @Test func calculatesWithACommaInNumbers() throws {
        let text = "1,5;2,25\n"
        var book = try CSVReader.workbook(text, CSVForm(of: text), sheetName: "Sanaw")
        #expect(book["A1"] == .number(1.5))
        try book.type("3.75", into: cell("A1"), of: 1)
        #expect(String(decoding: try book.csv(of: 1, CSVForm(of: text)), as: UTF8.self) == "3,75;2,25\n")
    }
}
