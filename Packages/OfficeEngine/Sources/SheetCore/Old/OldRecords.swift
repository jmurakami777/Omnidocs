import Foundation
import OOXMLCore

/// What an old Excel file consists of: a number for the kind, the length, and the content.
struct OldRecord {
    enum Kind: Int {
        case formula = 0x06, end = 0x0A, date1904 = 0x22, leftMargin = 0x26, rightMargin = 0x27, topMargin = 0x28
        case bottomMargin = 0x29, password = 0x2F, font = 0x31, more = 0x3C, window = 0x3D, pane = 0x41
        case codePage = 0x42, usualWidth = 0x55, column = 0x7D, options = 0x81, sheet = 0x85, palette = 0x92
        case standardWidth = 0x99, page = 0xA1, numbers = 0xBD, blanks = 0xBE, richText = 0xD6, look = 0xE0
        case merged = 0xE5, texts = 0xFC, sharedText = 0xFD, blank = 0x201, number = 0x203, text = 0x204
        case boolOrError = 0x205, result = 0x207, row = 0x208, usualHeight = 0x225, view = 0x23E, shortNumber = 0x27E
        case format = 0x41E, start = 0x809
    }

    /// Nil: of no interest here.
    let kind: Kind?
    let data: [UInt8]
}

/// Goes through the records of the globals, or of one sheet, without the charts that stand between them.
struct OldRecords {
    private let bytes: [UInt8]
    private var place: Int
    private var depth = 0

    init(_ bytes: [UInt8], from place: Int) {
        (self.bytes, self.place) = (bytes, place)
    }

    /// Nil at the end.
    mutating func next() -> OldRecord? {
        while let record = read() {
            switch record.kind {
            case .start:
                depth += 1
                if depth == 1 { return record }
            case .end:
                depth -= 1
                if depth <= 0 { return nil }
            default:
                if depth == 1 { return record }
            }
        }
        return nil
    }

    /// The parts that did not fit into the last record.
    mutating func rest() -> [[UInt8]] {
        var parts: [[UInt8]] = []
        while bytes.number16(place) == OldRecord.Kind.more.rawValue, let record = read() { parts.append(record.data) }
        return parts
    }

    private mutating func read() -> OldRecord? {
        guard place >= 0, place + 4 <= bytes.count else { return nil }
        let kind = bytes.number16(place), start = place + 4, end = start + bytes.number16(place + 2)
        guard end <= bytes.count else { return nil }
        place = end
        return OldRecord(kind: OldRecord.Kind(rawValue: kind), data: Array(bytes[start..<end]))
    }
}

/// Reads texts, which can go on in the next record.
struct OldTextReader {
    private let parts: [[UInt8]]
    private var part = 0, place: Int
    /// Before Excel 97, texts had one byte for a letter, in the alphabet of the country.
    private let encoding: String.Encoding?

    init(_ parts: [[UInt8]], from place: Int = 0, encoding: String.Encoding?) {
        (self.parts, self.place, self.encoding) = (parts, place, encoding)
    }

    private mutating func findNext() -> Bool {
        while part < parts.count, place >= parts[part].count {
            place -= parts[part].count
            part += 1
        }
        return part < parts.count
    }

    mutating func byte() throws(OfficeError) -> Int {
        guard findNext() else { throw .damaged }
        defer { place += 1 }
        return Int(parts[part][place])
    }

    mutating func number16() throws(OfficeError) -> Int { try byte() | byte() << 8 }
    mutating func number32() throws(OfficeError) -> Int { try number16() | number16() << 16 }

    /// - Parameter isLong: whether two bytes hold the length, and not one.
    mutating func text(isLong: Bool) throws(OfficeError) -> String {
        let count = isLong ? try number16() : try byte()
        if let encoding { return try oldText(count, encoding) }
        let flags = try byte()
        let looks = flags & 8 != 0 ? try number16() : 0, extra = flags & 4 != 0 ? try number32() : 0
        let text = try letters(count, isWide: flags & 1 != 0)
        // Where the look changes, and the pronunciation.
        place += looks * 4 + extra
        return text
    }

    private mutating func letters(_ count: Int, isWide: Bool) throws(OfficeError) -> String {
        var letters: [UInt16] = [], isWide = isWide
        letters.reserveCapacity(count)
        while letters.count < count {
            let old = part
            guard findNext() else { throw .damaged }
            // A new part says again how wide its letters are.
            if part != old { isWide = try byte() & 1 != 0 }
            letters.append(UInt16(isWide ? try number16() : try byte()))
        }
        return String(decoding: letters, as: UTF16.self)
    }

    private mutating func oldText(_ count: Int, _ encoding: String.Encoding) throws(OfficeError) -> String {
        var bytes: [UInt8] = []
        for _ in 0..<count { bytes.append(UInt8(try byte())) }
        return String(bytes: bytes, encoding: encoding) ?? String(bytes: bytes, encoding: .isoLatin1) ?? ""
    }
}
