import Foundation

public enum XMLError: Error, Equatable, Sendable {
    /// Not well-formed. The number says how many bytes come before the mistake.
    case damaged(at: Int)
    /// Document types can load other files and grow without end. No Office file has one.
    case notAllowed
    case tooDeep
    case tooLarge
}

public struct XMLAttribute: Hashable, Sendable {
    public let name: String
    public let value: String

    public init(_ name: String, _ value: String) {
        self.name = name
        self.value = value
    }
}

/// Cuts XML into its parts, one after the other, without building anything. For large tables.
///
/// Names have the usual prefix of Office, whatever the file calls it: "w:p" is always a paragraph in Word, and
/// "row" is always a row in Excel.
public struct XMLScanner {
    public enum Token: Equatable, Sendable {
        case start(String, [XMLAttribute], isEmpty: Bool)
        case end(String)
        case text(String)
        /// A comment or an instruction, as it is written.
        case other(String)
    }

    public static let maximumDepth = 512
    /// Elements and attributes in one tree. A phone has no memory for more.
    static let mostParts = 4_000_000

    private let bytes: [UInt8]
    private var position = 0
    /// The names of the open elements, as the file writes them.
    private var openNames: [String] = []
    private var names = XMLNames()

    public init(_ data: Data) {
        bytes = Self.utf8(data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { position = 3 }
    }

    /// Office may also write UTF-16.
    private static func utf8(_ data: Data) -> [UInt8] {
        let start = data.prefix(4)
        let isUTF16 = start.starts(with: [0xFF, 0xFE]) || start.starts(with: [0xFE, 0xFF])
            || start.elementsEqual([0x3C, 0, 0x3F, 0]) || start.elementsEqual([0, 0x3C, 0, 0x3F])
        guard isUTF16 else { return [UInt8](data) }
        let encoding: String.Encoding = start.first == 0x3C ? .utf16LittleEndian
                : start.first == 0 ? .utf16BigEndian : .utf16
        return String(data: data, encoding: encoding).map { Array($0.utf8) } ?? [UInt8](data)
    }

    /// Nil at the end.
    public mutating func next() throws(XMLError) -> Token? {
        while position < bytes.count {
            if bytes[position] != UInt8(ascii: "<") {
                let start = position
                while position < bytes.count, bytes[position] != UInt8(ascii: "<") { position += 1 }
                if openNames.isEmpty {
                    guard bytes[start..<position].allSatisfy(Self.isSpace) else { throw .damaged(at: start) }
                    continue
                }
                return .text(try decoded(start..<position, inAttribute: false))
            }
            guard position + 1 < bytes.count else { throw .damaged(at: position) }
            switch bytes[position + 1] {
            case UInt8(ascii: "/"): return try endTag()
            case UInt8(ascii: "!"): if let token = try declaration() { return token }
            case UInt8(ascii: "?"): if let token = try instruction() { return token }
            default: return try startTag()
            }
        }
        guard openNames.isEmpty else { throw .damaged(at: position) }
        return nil
    }

    // MARK: Tags

    private mutating func startTag() throws(XMLError) -> Token {
        position += 1
        let name = try readName()
        var attributes: [XMLAttribute] = []
        while true {
            skipSpace()
            guard position < bytes.count else { throw .damaged(at: position) }
            let byte = bytes[position]
            if byte == UInt8(ascii: ">") || byte == UInt8(ascii: "/") { break }
            attributes.append(try attribute())
        }
        let isEmpty = bytes[position] == UInt8(ascii: "/")
        if isEmpty { position += 1 }
        guard position < bytes.count, bytes[position] == UInt8(ascii: ">") else { throw .damaged(at: position) }
        position += 1
        guard openNames.count < Self.maximumDepth else { throw .tooDeep }
        names.open(&attributes)
        let usual = names.usual(name)
        if isEmpty { names.close() } else { openNames.append(name) }
        return .start(usual, attributes, isEmpty: isEmpty)
    }

    private mutating func attribute() throws(XMLError) -> XMLAttribute {
        let name = try readName()
        skipSpace()
        guard position < bytes.count, bytes[position] == UInt8(ascii: "=") else { throw .damaged(at: position) }
        position += 1
        skipSpace()
        guard position < bytes.count else { throw .damaged(at: position) }
        guard bytes[position] == UInt8(ascii: "\"") || bytes[position] == UInt8(ascii: "'") else {
            throw .damaged(at: position)
        }
        let quote = bytes[position], start = position + 1
        position = start
        while position < bytes.count, bytes[position] != quote { position += 1 }
        guard position < bytes.count else { throw .damaged(at: start) }
        let value = try decoded(start..<position, inAttribute: true)
        position += 1
        return XMLAttribute(name, value)
    }

    private mutating func endTag() throws(XMLError) -> Token {
        let start = position
        position += 2
        let name = try readName()
        skipSpace()
        guard position < bytes.count, bytes[position] == UInt8(ascii: ">"), openNames.popLast() == name else {
            throw .damaged(at: start)
        }
        position += 1
        let usual = names.usual(name)
        names.close()
        return .end(usual)
    }

    private mutating func readName() throws(XMLError) -> String {
        let start = position
        while position < bytes.count, !Self.endsName(bytes[position]) { position += 1 }
        guard position > start else { throw .damaged(at: start) }
        return String(decoding: bytes[start..<position], as: UTF8.self)
    }

    private mutating func skipSpace() {
        while position < bytes.count, Self.isSpace(bytes[position]) { position += 1 }
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x0A || byte == 0x0D || byte == 0x09
    }

    private static func endsName(_ byte: UInt8) -> Bool {
        isSpace(byte) || byte == UInt8(ascii: ">") || byte == UInt8(ascii: "/") || byte == UInt8(ascii: "=")
            || byte == UInt8(ascii: "<") || byte == UInt8(ascii: "\"") || byte == UInt8(ascii: "'")
    }

    // MARK: Everything that is no element

    /// A comment, or text that is written without "&lt;" and the like.
    private mutating func declaration() throws(XMLError) -> Token? {
        let start = position
        if follows("<!--") {
            try skip(to: "-->", from: start + 4)
            return openNames.isEmpty ? nil : .other(String(decoding: bytes[start..<position], as: UTF8.self))
        }
        guard follows("<![CDATA["), !openNames.isEmpty else { throw .notAllowed }
        try skip(to: "]]>", from: start + 9)
        return .text(String(decoding: bytes[start + 9..<position - 3], as: UTF8.self))
    }

    private mutating func instruction() throws(XMLError) -> Token? {
        let start = position
        try skip(to: "?>", from: start + 2)
        return openNames.isEmpty ? nil : .other(String(decoding: bytes[start..<position], as: UTF8.self))
    }

    private func follows(_ text: StaticString, at place: Int? = nil) -> Bool {
        let place = place ?? position, length = text.utf8CodeUnitCount
        guard place + length <= bytes.count else { return false }
        return text.withUTF8Buffer { $0.elementsEqual(bytes[place..<place + length]) }
    }

    private mutating func skip(to end: StaticString, from start: Int) throws(XMLError) {
        var place = start
        while place < bytes.count {
            if follows(end, at: place) {
                position = place + end.utf8CodeUnitCount
                return
            }
            place += 1
        }
        throw .damaged(at: position)
    }

    // MARK: Text

    private func decoded(_ range: Range<Int>, inAttribute: Bool) throws(XMLError) -> String {
        let isPlain = bytes[range].allSatisfy { byte in
            byte != UInt8(ascii: "&") && byte != 0x0D && !(inAttribute && (byte == 0x0A || byte == 0x09))
        }
        if isPlain { return String(decoding: bytes[range], as: UTF8.self) }

        var result: [UInt8] = []
        result.reserveCapacity(range.count)
        var place = range.lowerBound
        while place < range.upperBound {
            switch bytes[place] {
            case UInt8(ascii: "&"):
                guard let end = bytes[place..<min(range.upperBound, place + 12)].firstIndex(of: UInt8(ascii: ";")),
                      let character = Self.character(named: bytes[place + 1..<end]) else { throw .damaged(at: place) }
                result += Array(String(character).utf8)
                place = end
            case 0x0D:
                // The ends of lines are always written the same way.
                if place + 1 < range.upperBound, bytes[place + 1] == 0x0A { place += 1 }
                result.append(inAttribute ? 0x20 : 0x0A)
            case 0x0A where inAttribute, 0x09 where inAttribute:
                result.append(0x20)
            default:
                result.append(bytes[place])
            }
            place += 1
        }
        return String(decoding: result, as: UTF8.self)
    }

    private static func character(named name: ArraySlice<UInt8>) -> Unicode.Scalar? {
        let name = String(decoding: name, as: UTF8.self)
        switch name {
        case "amp": return "&"
        case "lt": return "<"
        case "gt": return ">"
        case "quot": return "\""
        case "apos": return "'"
        default:
            guard name.hasPrefix("#") else { return nil }
            let isHexadecimal = name.hasPrefix("#x") || name.hasPrefix("#X")
            let digits = name.dropFirst(isHexadecimal ? 2 : 1)
            return UInt32(digits, radix: isHexadecimal ? 16 : 10).flatMap(Unicode.Scalar.init)
        }
    }
}
