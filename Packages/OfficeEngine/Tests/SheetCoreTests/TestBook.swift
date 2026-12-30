import Foundation
import FormulaCore
import OOXMLCore
@testable import SheetCore

/// Files made by hand, with things that this app does not know.
struct TestBook {
    let folder: URL

    init() throws {
        folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }

    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let links = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let types = "application/vnd.openxmlformats-officedocument."

    /// - Parameters:
    ///   - sheets: name and what stands inside of the element for the sheet.
    ///   - parts: more parts, with their type and the number of the sheet that uses them.
    func file(
        _ sheets: [(name: String, xml: String)], names: String = "", texts: String = "", styles: String? = nil,
        parts: [(path: String, type: String, kind: String, sheet: Int, xml: String)] = []
    ) throws -> URL {
        var package = OfficePackage()
        let book = PartName("/xl/workbook.xml")
        var document = Relationships(of: nil), relationships = Relationships(of: book), list = ""
        _ = document.add("officeDocument", to: book)
        package.set(document, of: nil)
        for (index, sheet) in sheets.enumerated() {
            let part = PartName("/xl/worksheets/sheet\(index + 1).xml")
            list += "<sheet name=\"\(sheet.name)\" sheetId=\"\(index + 1)\" r:id=\""
                + relationships.add("worksheet", to: part) + "\"/>"
            let xml = "<worksheet xmlns=\"\(Self.main)\" xmlns:r=\"\(Self.links)\">\(sheet.xml)</worksheet>"
            package.set(Data(xml.utf8), for: part, type: Self.types + "spreadsheetml.worksheet+xml")
            var own = Relationships(of: part)
            for extra in parts where extra.sheet == index {
                _ = own.add(extra.kind, to: PartName(extra.path))
                package.set(Data(extra.xml.utf8), for: PartName(extra.path), type: Self.types + extra.type)
            }
            if !own.all.isEmpty { package.set(own, of: part) }
        }
        if !texts.isEmpty {
            let part = PartName("/xl/sharedStrings.xml")
            _ = relationships.add("sharedStrings", to: part)
            let xml = "<sst xmlns=\"\(Self.main)\">\(texts)</sst>"
            package.set(Data(xml.utf8), for: part, type: Self.types + "spreadsheetml.sharedStrings+xml")
        }
        if let styles {
            let part = PartName("/xl/styles.xml")
            _ = relationships.add("styles", to: part)
            let xml = "<styleSheet xmlns=\"\(Self.main)\">\(styles)</styleSheet>"
            package.set(Data(xml.utf8), for: part, type: Self.types + "spreadsheetml.styles+xml")
        }
        let start = "<workbook xmlns=\"\(Self.main)\" xmlns:r=\"\(Self.links)\">"
        let xml = "\(start)<sheets>\(list)</sheets>\(names)</workbook>"
        package.set(Data(xml.utf8), for: book, type: Self.types + "spreadsheetml.sheet.main+xml")
        package.set(relationships, of: book)
        let file = folder.appending(path: UUID().uuidString + ".xlsx")
        try package.write(to: file)
        return file
    }

    /// Writes a workbook, and opens the file again. The build keeps the file, so that Excel can open it too.
    func again(
        _ book: Workbook, isStale: Bool = false, _ test: String = #function, _ line: Int = #line
    ) throws -> (book: Workbook, package: OfficePackage) {
        let file = folder.appending(path: UUID().uuidString + ".xlsx")
        try book.write(to: file, isStale: isStale)
        if let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            let sample = "book-\(test.prefix { $0 != "(" })-\(line).xlsx"
            try Data(contentsOf: file).write(to: URL(filePath: place).appending(path: sample))
        }
        return (try Workbook(file), try OfficePackage(file))
    }
}

extension Workbook {
    /// The value of a cell in one of the sheets.
    subscript(_ name: String, sheet sheet: Int = 0) -> CellValue {
        CellPosition(name).flatMap { sheets[sheet].grid[$0]?.value } ?? .empty
    }

    func formula(_ name: String, sheet: Int = 0) -> String? {
        CellPosition(name).flatMap { sheets[sheet].grid[$0]?.formula?.text }
    }

    func look(_ name: String, sheet: Int = 0) -> CellLook {
        styles[look: CellPosition(name).map { sheets[sheet].look(at: $0) } ?? 0]
    }

    /// Types into cells of the first sheet.
    static func with(_ texts: KeyValuePairs<String, String>) throws -> Workbook {
        var book = Workbook()
        for (name, text) in texts { try book.type(text, into: CellPosition(name) ?? .first, of: 1) }
        return book
    }
}

extension CellPosition {
    static let first = CellPosition(row: 0, column: 0)
}

func range(_ name: String) -> CellRange { CellRange(name) ?? CellRange(.first) }
func cell(_ name: String) -> CellPosition { CellPosition(name) ?? .first }
