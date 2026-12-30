import Foundation
import FormulaCore
import OOXMLCore
@testable import SheetCore
import Testing

/// The files were made with Excel.
struct OldWorkbookTests {
    private func url(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: "Files/" + name, withExtension: "xls"))
    }

    private func value(_ name: String, _ sheet: Sheet) -> CellValue? {
        CellPosition(name).flatMap { sheet.grid[$0]?.value }
    }

    @Test func readsValues() throws {
        let book = try Workbook(old: url("old"))
        #expect(book.sheets.map(\.name) == ["Býujet", "Empty", "Secret"])
        #expect(book.sheets.map(\.visibility) == [.visible, .visible, .hidden])
        let sheet = book.sheets[0]
        #expect(value("A1", sheet) == .text("Hasabat Şa") && value("A2", sheet) == .text("Бюджет"))
        #expect(value("A3", sheet) == .text("서울") && value("A4", sheet) == .text("emoji 😀"))
        #expect(value("B2", sheet) == .number(1234.5) && value("B3", sheet) == .number(7))
        #expect(value("B9", sheet) == .number(0.25) && value("B8", sheet) == .bool(true))
        #expect(value("A1", book.sheets[2]) == .number(5) && book.sheets[1].grid.count == 0)
        #expect(!book.date1904 && book.firstShown == sheet.id)
    }

    @Test func keepsWhatFormulasGave() throws {
        let sheet = try Workbook(old: url("old")).sheets[0]
        #expect(value("B4", sheet) == .number(1241.5) && value("B5", sheet) == .error(.division))
        #expect(value("B6", sheet) == .bool(true) && value("B7", sheet) == .text("서울!"))
        #expect(sheet.grid[CellPosition(row: 3, column: 1)]?.formula == nil)
    }

    @Test func readsLooks() throws {
        let book = try Workbook(old: url("old")), sheet = book.sheets[0]
        func look(_ name: String) throws -> CellLook {
            book.styles[look: sheet.look(at: try #require(CellPosition(name)))]
        }
        let title = try look("A1")
        #expect(title.isBold && title.fontSize == 14 && title.horizontal == .center)
        #expect(title.textColor.flatMap(book.styles.palette.rgb) == 0xFF0000)
        #expect(title.fill != nil)
        let second = try look("A2")
        #expect(second.fontName == "Arial" && second.isItalic && second.underline == .single && second.wraps)
        #expect(try look("B2").format.text(.number(1234.5)) == "1,234.50")
        #expect(try look("B9").format.text(.number(0.25)) == "25%")
        let date = try #require(sheet.grid[CellPosition(row: 2, column: 2)])
        #expect(book.styles[look: date.look].format.text(date.value) == "01.02.2027")
        #expect(try look("B4").lines[.top]?.style == .thick && look("B4").lines[.left] == nil)
        #expect(try look("A10").vertical == .top)
        #expect(try look("K60").fill.flatMap(book.styles.palette.rgb) == 0xFFFF00)
    }

    @Test func readsTheLayout() throws {
        let sheet = try Workbook(old: url("old")).sheets[0]
        #expect(sheet.merges == [CellRange(rows: 9...10, columns: 0...2)])
        #expect(sheet.frozen == (1, 1) && sheet.hidesGridLines)
        #expect(sheet.columnRuns.contains { $0.columns == 4...4 && $0.isHidden })
        #expect(sheet.columnRuns.contains { $0.columns == 0...0 && $0.width > 150 && !$0.isHidden })
        #expect(sheet.isHidden(row: 11) && !sheet.isHidden(row: 1))
        // Excel has made whole pixels of 40 points.
        #expect(sheet.grid[row: 1].flatMap(sheet.height(of:)) == 39.95)
    }

    /// More texts than one record can hold, a chart in the middle, and the calendar that starts in 1904.
    @Test func readsLongLists() throws {
        let book = try Workbook(old: url("many")), wide = "서울Ж"
        #expect(book.sheets.map(\.name) == ["Many"], "A sheet with only a chart stays behind")
        let sheet = book.sheets[0]
        var wrong: [Int] = []
        for row in 0..<1_500 {
            let first = "row \(row) " + String(repeating: "abc", count: row % 7)
            let second = "\(wide)\(row) " + String(repeating: wide, count: row % 5)
            let cells = [0, 1].map { sheet.grid[CellPosition(row: row, column: $0)]?.value }
            if cells != [.text(first), .text(second)] { wrong.append(row) }
        }
        #expect(wrong.isEmpty)
        #expect(value("D5", sheet) == .number(7.5))
        #expect(value("D6", sheet) == .text(String(repeating: wide, count: 4_000)))
        #expect(value("F20", sheet) == .text("after chart"))
        #expect(sheet.merges == [CellRange(rows: 19...20, columns: 5...6)])
        let date = try #require(sheet.grid[CellPosition(row: 0, column: 3)])
        #expect(book.date1904)
        #expect(book.styles[look: date.look].format.text(date.value, date1904: true) == "2027/02/01")
        #expect(book.printSetup(of: sheet.id).isLandscape)
    }

    @Test func readsFilesOf1995() throws {
        let book = try Workbook(old: url("excel95")), sheet = book.sheets[0]
        #expect(sheet.name == "Old" && value("A1", sheet) == .text("Dün") && value("B1", sheet) == .number(2.5))
        #expect(value("B2", sheet) == .number(5) && value("B3", sheet) == .text("Dünx"))
        #expect(value("C2", sheet) == .number(1_234_567))
        let look = book.styles[look: sheet.look(at: CellPosition(row: 0, column: 0))]
        #expect(look.isBold && look.fill.flatMap(book.styles.palette.rgb) == 0xFFFF00)
        #expect(look.lines[.bottom]?.style == .thin && look.lines[.top] == nil)
    }

    @Test(arguments: ["old", "many", "excel95"]) func canBeSaved(name: String) throws {
        let files = try TestBook()
        defer { files.remove() }
        let old = try Workbook(old: url(name)), file = files.folder.appending(path: "\(name).xlsx")
        try old.write(to: file)
        let new = try Workbook(file)
        #expect(new.sheets.map(\.name) == old.sheets.map(\.name) && new.date1904 == old.date1904)
        #expect(new.sheets.map(\.merges) == old.sheets.map(\.merges) && new.firstShown == old.firstShown)
        var before: [CellValue] = [], after: [CellValue] = []
        old.sheets[0].grid.forEachRow { _, row in before += row.cells.map(\.value) }
        new.sheets[0].grid.forEachRow { _, row in after += row.cells.map(\.value) }
        #expect(before == after)
        #expect(new.styles.looks == old.styles.looks)
        guard let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] else { return }
        let sample = URL(filePath: place).appending(path: "book-from-\(name).xlsx")
        try? FileManager.default.removeItem(at: sample)
        try FileManager.default.copyItem(at: file, to: sample)
    }

    // MARK: What cannot be read

    @Test func refusesPasswords() throws {
        let file = try url("locked")
        #expect(throws: OfficeError.passwordProtected) { try Workbook(old: file) }
    }

    @Test func refusesOtherFiles() throws {
        let files = try TestBook()
        defer { files.remove() }
        let file = files.folder.appending(path: "a.xls")
        try Data("<html><table></table></html>".utf8).write(to: file)
        #expect(throws: OfficeError.otherFormat) { try Workbook(old: file) }
        // New files with the old name are fine.
        try? FileManager.default.removeItem(at: file)
        try Workbook(sheetName: "Täze").write(to: file)
        #expect(try Workbook(old: file).sheets.map(\.name) == ["Täze"])
    }

    /// A small part that follows itself and claims four gigabytes, and many names for the same sheet.
    @Test(.timeLimit(.minutes(1))) func refusesFilesThatWantToFillTheMemory() throws {
        let files = try TestBook()
        defer { files.remove() }
        let file = files.folder.appending(path: "a.xls"), whole = try [UInt8](Data(contentsOf: url("old")))
        func put(_ number: UInt32, at place: Int, in bytes: inout [UInt8]) {
            for index in 0..<4 { bytes[place + index] = UInt8(truncatingIfNeeded: number >> (8 * index)) }
        }
        var bytes = whole
        let names = (Int(whole.number32(48)) + 1) * 512, summary = whole.number32(names + 2 * 128 + 116)
        put(0xFFFF_FFF0, at: 56, in: &bytes)
        put(0xFFFF_FF00, at: names + 128 + 120, in: &bytes)
        put(summary, at: 60, in: &bytes)
        put(summary, at: names + 116, in: &bytes)
        for index in 0..<512 { bytes[(Int(summary) + 1) * 512 + index] = 0 }
        #expect(try CompoundFile(bytes).stream("Workbook")?.count == 4_096)
        try Data(bytes).write(to: file)
        #expect(throws: OfficeError.self) { try Workbook(old: file) }

        // The entries of the sheets stand near the start of the file.
        let entries = (512..<whole.count - 4).filter { whole.number16($0) == 0x85 && whole.number16($0 + 2) < 40 }
        let first = try #require(entries.first)
        try #require(entries.count >= 3)
        bytes = whole
        put(whole.number32(first + 4), at: entries[1] + 4, in: &bytes)
        try Data(bytes).write(to: file)
        #expect(throws: OfficeError.damaged) { try Workbook(old: file) }
    }

    /// No damage may end the app, and nothing may go on forever.
    @Test func survivesDamage() throws {
        let files = try TestBook()
        defer { files.remove() }
        let file = files.folder.appending(path: "a.xls")
        var random = SystemRandomNumberGenerator(), read = 0
        for name in ["old", "excel95"] {
            let whole = try Data(contentsOf: url(name))
            for _ in 0..<150 {
                var data = whole
                for _ in 0..<Int.random(in: 1...20, using: &random) {
                    data[Int.random(in: 8..<data.count, using: &random)] = .random(in: 0...255, using: &random)
                }
                if Bool.random(using: &random) { data = data.prefix(Int.random(in: 0...data.count, using: &random)) }
                try data.write(to: file)
                if let book = try? Workbook(old: file) { read += book.sheets.count }
            }
        }
        #expect(read > 0)
    }
}
