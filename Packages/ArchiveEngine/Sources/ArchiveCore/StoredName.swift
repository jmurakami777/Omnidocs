/// A file name the way a ZIP file stores it: bytes that often do not say which encoding they use.
public struct StoredName: Equatable, Sendable {
    private static let unicodePathField = 0x7075

    public let bytes: [UInt8]
    /// The name, if the archive leaves no doubt about it.
    public let certain: String?

    /// - Parameter isMarkedUTF8: bit 11 in the flags of the entry.
    /// - Parameter extraField: 7-Zip and Info-ZIP put the real name here when the old encoding cannot hold it.
    public init(bytes: [UInt8], isMarkedUTF8: Bool = false, extraField: [UInt8] = []) {
        self.bytes = bytes
        // The field comes first: next to it, the stored name can be plain question marks.
        if let name = Self.unicodePath(in: extraField, for: bytes) {
            certain = name
        } else if isMarkedUTF8 || bytes.allSatisfy({ $0 < 0x80 }) {
            certain = String(validating: bytes, as: UTF8.self)
        } else {
            certain = nil
        }
    }

    /// The field holds a version, the checksum of the stored name and the name in UTF-8. The checksum
    /// matters: a tool that renames an entry without knowing this field leaves the old name in it.
    private static func unicodePath(in field: [UInt8], for name: [UInt8]) -> String? {
        var rest = field[...]
        while rest.count >= 4 {
            let id = littleEndian(rest.prefix(2)), size = littleEndian(rest.dropFirst(2).prefix(2))
            let content = rest.dropFirst(4).prefix(size)
            guard content.count == size else { return nil }
            if id == unicodePathField, content.first == 1,
               littleEndian(content.dropFirst().prefix(4)) == Int(Checksum.crc32(name)) {
                return String(validating: content.dropFirst(5), as: UTF8.self)
            }
            rest = rest.dropFirst(4 + size)
        }
        return nil
    }

    private static func littleEndian(_ bytes: ArraySlice<UInt8>) -> Int {
        bytes.reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}

enum Checksum {
    /// The checksum ZIP uses. Meant for short texts, not for files.
    static func crc32(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { checksum, byte in
            (0..<8).reduce(checksum ^ UInt32(byte)) { value, _ in
                value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1
            }
        }
    }
}
