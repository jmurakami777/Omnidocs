import Foundation
import FormulaCore
import OOXMLCore

extension Workbook {
    /// A new workbook with the values and looks of a file from before 2007 (.xls). Formulas become what they gave
    /// the last time. Charts, pictures, comments and macros stay behind.
    /// - Throws: `OfficeError`, or `CancellationError`.
    public init(old file: URL, shortDate: String = "dd.mm.yyyy") throws {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { throw OfficeError.damaged }
        // Some programs give new files the old name.
        if data.starts(with: [0x50, 0x4B]) {
            try self.init(file, shortDate: shortDate)
            return
        }
        let container = try CompoundFile([UInt8](data))
        guard let bytes = container.stream("Workbook", "Book") else {
            // This is how new files with a password look.
            throw container.stream("EncryptedPackage") == nil ? OfficeError.otherFormat : .passwordProtected
        }
        let globals = try OldGlobals(bytes)
        self.init(shortDate: shortDate)
        var new: [Sheet] = [], room = SheetReader.mostCells
        for entry in globals.sheets where entry.isTable {
            try Task.checkCancellation()
            // Anywhere else in the file there is no sheet, and many of them would hold the app up for long.
            guard bytes.number16(entry.place) == OldRecord.Kind.start.rawValue else { throw OfficeError.damaged }
            var old = OldSheet(globals.book, room: room), records = OldRecords(bytes, from: entry.place)
            try old.read(&records)
            room -= old.count
            let name = SheetName.free(entry.name, among: new.map(\.name))
            var sheet = old.sheet(new.count + 1, name)
            sheet.visibility = entry.visibility
            if entry.isFirst { active = sheet.id }
            new.append(sheet)
        }
        guard new.contains(where: { $0.visibility == .visible }) else { throw OfficeError.damaged }
        sheets = new
        lastID = new.count
        styles = StyleSheet(globals.styles.xml, shortDate: shortDate)
        date1904 = globals.date1904
        guard date1904 else { return }
        root = root.setting(XMLElement("workbookPr", ["date1904": "1"]), order: ["workbookPr", "bookViews", "sheets"])
    }
}

/// What all sheets of an old file share.
struct OldGlobals {
    struct Entry {
        let place: Int
        let name: String
        let visibility: Sheet.Visibility
        let isTable: Bool
        let isFirst: Bool
    }

    private static let mostSheets = 5_000
    private(set) var sheets: [Entry] = []
    private(set) var styles = OldStyles()
    private(set) var date1904 = false
    private var texts: [String] = []
    private var encoding: String.Encoding?

    var book: OldSheet.Book { OldSheet.Book(texts: texts, looks: styles.looks.count, encoding: encoding) }

    init(_ bytes: [UInt8]) throws {
        var records = OldRecords(bytes, from: 0)
        guard let start = records.next(), start.kind == .start else { throw OfficeError.damaged }
        // Since Excel 97 all letters of the world have a place.
        let isOld = start.data.number16(0) < 0x600
        if isOld { encoding = .windowsCP1252 }
        var first = 0, places: Set<Int> = []
        while let record = records.next() {
            let data = record.data
            let encoding = encoding
            func text(from place: Int, isLong: Bool) throws(OfficeError) -> String {
                var reader = OldTextReader([data], from: place, encoding: encoding)
                return try reader.text(isLong: isLong)
            }
            switch record.kind {
            case .password: throw OfficeError.passwordProtected
            case .codePage where isOld: self.encoding = Self.encoding(data.number16(0))
            case .date1904: date1904 = data.number16(0) == 1
            case .window: first = data.number16(10)
            case .font: styles.addFont(data, name: try text(from: 14, isLong: false))
            case .format: styles.addFormat(data.number16(0), try text(from: 2, isLong: !isOld))
            case .look: styles.addLook(data, isOld: isOld)
            case .palette: styles.setPalette(data)
            case .sheet:
                let place = Int(data.number32(0))
                // One sheet under many names could fill the memory.
                guard data.count > 6, sheets.count < Self.mostSheets, places.insert(place).inserted else {
                    throw OfficeError.damaged
                }
                let states: [UInt8: Sheet.Visibility] = [1: .hidden, 2: .veryHidden]
                sheets.append(Entry(
                    place: place, name: try text(from: 6, isLong: false),
                    visibility: states[data[4] & 3] ?? .visible, isTable: data[5] == 0, isFirst: sheets.count == first
                ))
            case .texts: texts = try Self.texts([data] + records.rest())
            default: break
            }
        }
    }

    private static func texts(_ parts: [[UInt8]]) throws -> [String] {
        var reader = OldTextReader(parts, encoding: nil), texts: [String] = []
        _ = try reader.number32()
        let count = try reader.number32()
        // Each needs three bytes at least.
        guard count <= parts.reduce(0, { $0 + $1.count }) / 3 else { throw OfficeError.damaged }
        texts.reserveCapacity(count)
        for number in 0..<count {
            if number % 10_000 == 0 { try Task.checkCancellation() }
            texts.append(TableWriter.shortened(try reader.text(isLong: true)))
        }
        return texts
    }

    private static func encoding(_ page: Int) -> String.Encoding {
        switch page {
        case 1250: .windowsCP1250
        case 1251: .windowsCP1251
        case 1253: .windowsCP1253
        case 1254: .windowsCP1254
        case 932: .shiftJIS
        case 10_000, 0x8000: .macOSRoman
        default: .windowsCP1252
        }
    }
}
