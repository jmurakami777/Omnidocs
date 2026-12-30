import Foundation
import OOXMLCore
import Testing
@testable import SheetCore

struct TableWriterTests {
    private static let zone = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// 5 February 2027, 09:30 in Seoul.
    private static let date = Date(timeIntervalSince1970: 1_801_787_400)

    /// What people really write, and what programs like to change.
    static let table = DataTable(
        name: "Sorag / опрос: 설문 [2027]?",
        columns: [
            DataTable.Column("No.", width: 6), DataTable.Column("Sent", width: 17), DataTable.Column("Ady – Имя – 이름"),
            DataTable.Column("Rating", width: 8),
        ],
        rows: [
            [.number(1), .date(date), .text("Öwezow Çary, žurnal, ňe, şäher, ýüz"), .number(5)],
            [.number(2), .date(date), .text("Щукин Ёж, подъезд"), .number(4.5)],
            [.number(3), .empty, .text("홍길동, 대한민국"), .empty],
            [.number(4), .date(date), .text("007")],
            [.number(5), .date(date), .text("=1+1")],
            [.number(6), .date(date), .text("+993 12 345678")],
            [.number(7), .date(date), .text("1/2")],
            [.number(8), .date(date), .text("Two\r\nlines, \"quoted\" & <marked>")],
            [.number(9), .date(date), .text("  spaces and _x0041_ and \u{1}\u{FFFF}signs  ")],
            [.number(10), .date(date), .text("@SUM(A1:A2)")],
        ]
    )

    private func file(_ name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    /// For a look with Excel.
    private func publish(_ file: URL, as name: String) {
        guard let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] else { return }
        try? FileManager.default.copyItem(at: file, to: URL(fileURLWithPath: place).appendingPathComponent(name))
    }

    @Test func writesAnExcelFile() throws {
        let url = try file("Опрос.xlsx")
        var second = Self.table
        second.rows = []
        try TableWriter(zone: Self.zone).write([Self.table, second], to: url)
        publish(url, as: "sheet-table.xlsx")

        let package = try OfficePackage(url), main = try package.mainPart()
        #expect(main.type.hasSuffix("sheet.main+xml"))
        let workbook = try #require(try package.xml(of: main.name)?.first("sheets"))
        #expect(workbook.all("sheet").map { $0["name"] } == [
            "Sorag   опрос  설문  2027", "Sorag   опрос  설문  2027 (2)",
        ])
        let sheet = try #require(try package.xml(of: PartName("/xl/worksheets/sheet1.xml")))
        let rows = try #require(sheet.first("sheetData")).all("row")
        #expect(rows.count == 11)
        #expect(rows[1].all("c").map { $0["r"] } == ["A2", "B2", "C2", "D2"])
        #expect(rows[3].all("c").map { $0["r"] } == ["A4", "C4"])
        let texts = rows.dropFirst().map { row in
            row.all("c").first { $0["r"]?.hasPrefix("C") == true }?.at("is", "t")?.text
        }
        #expect(texts[3] == "007" && texts[4] == "=1+1" && texts[6] == "1/2")
        #expect(texts[7] == "Two\nlines, \"quoted\" & <marked>")
        #expect(texts[8] == "  spaces and _x005F_x0041_ and signs  ")
        #expect(rows[1].all("c")[1].first("v")?.text == "46423.39583333333")
    }

    @Test func knowsTheLimitsOfExcel() throws {
        let letters = String(repeating: "한", count: 40_000)
        #expect(TableWriter.shortened(letters).utf16.count == TableWriter.mostLetters)
        #expect(TableWriter.shortened("short") == "short")
        // A letter of several signs is never cut in two.
        let flags = String(repeating: "🇹🇲", count: 10_000)
        #expect(TableWriter.shortened(flags).dropLast().allSatisfy { $0 == "🇹🇲" })
        let wide = DataTable(name: "", columns: [], rows: [Array(repeating: .empty, count: 16_385)])
        #expect(throws: OfficeError.tooLarge) { try TableWriter().write([wide], to: file("wide.xlsx")) }
        #expect(throws: OfficeError.tooLarge) { try TableWriter().write([], to: file("none.xlsx")) }
    }

    @Test(arguments: [
        ("", "Sheet"), ("'Quoted'", "Quoted"), ("History", "Sheet"), ("a/b", "a b"), ("  \n ", "Sheet"),
        ("Türkmenistanyň daşary işler ministrligi", "Türkmenistanyň daşary işler min"),
    ])
    func namesSheets(wanted: String, name: String) {
        #expect(SheetName.free(wanted, among: []) == name)
    }

    @Test func neverUsesANameTwice() {
        #expect(SheetName.free("Data", among: ["DATA", "data (2)"]) == "Data (3)")
        let long = String(repeating: "x", count: 31)
        #expect(SheetName.free(long, among: [long]) == String(repeating: "x", count: 27) + " (2)")
    }

    @Test(arguments: [(0, "A"), (25, "Z"), (26, "AA"), (701, "ZZ"), (702, "AAA"), (16_383, "XFD")])
    func namesColumns(index: Int, name: String) {
        #expect(CellName.column(index) == name)
    }

    // MARK: CSV

    @Test func writesCSV() throws {
        let data = CSVWriter(guardsAgainstFormulas: true, zone: Self.zone).data(Self.table), url = try file("a.csv")
        try data.write(to: url)
        publish(url, as: "sheet-table.csv")
        #expect(data.starts(with: [0xEF, 0xBB, 0xBF]))
        let lines = String(decoding: data.dropFirst(3), as: UTF8.self).components(separatedBy: "\r\n")
        #expect(lines[0] == "No.,Sent,Ady – Имя – 이름,Rating")
        #expect(lines[1] == "1,2027-02-05 09:30,\"Öwezow Çary, žurnal, ňe, şäher, ýüz\",5")
        #expect(lines[3] == "3,,\"홍길동, 대한민국\",")
        #expect(lines[4] == "4,2027-02-05 09:30,007")
        #expect(lines[5] == "5,2027-02-05 09:30,'=1+1")
        #expect(lines[6] == "6,2027-02-05 09:30,+993 12 345678")
        #expect(lines[8] == "8,2027-02-05 09:30,\"Two")
        #expect(lines[9] == "lines, \"\"quoted\"\" & <marked>\"")
        // With one invalid sign Excel would not recognise any letter of the file.
        #expect(lines[10] == "9,2027-02-05 09:30,\"  spaces and _x0041_ and signs  \"")
        #expect(lines.last?.isEmpty == true)
    }

    @Test(arguments: CSVWriter.Separator.allCases)
    func separates(by separator: CSVWriter.Separator) {
        let sign = separator.rawValue
        let table = DataTable(name: "", columns: [], rows: [[.number(1), .number(-2.5), .text("a\(sign)b")]])
        let text = String(decoding: CSVWriter(separator: separator).data(table).dropFirst(3), as: UTF8.self)
        #expect(text == "\r\n1\(sign)-2.5\(sign)\"a\(sign)b\"\r\n")
    }

    @Test(arguments: [
        ("=1", true), ("@a", true), ("\t=1", true), ("+cmd|' /C calc'!A0", true), ("-1+HYPERLINK(\"a\")", true),
        // Excel would calculate 82 - 10 - 1234.
        ("+82-10-1234", true), ("-12,5", false), ("+82 10 1234 5678", false), ("a=1", false), ("", false),
    ])
    func recognisesFormulas(text: String, isFormula: Bool) {
        #expect(CSVWriter.looksLikeFormula(text) == isFormula)
    }
}
