import Foundation

/// Puts ZIP files together byte by byte, also such that no proper tool would write.
struct RawZip {
    var name: [UInt8]
    var content = Data("x".utf8)
    var flags: UInt16 = 0
    /// How Unix describes a file: its kind and who may use it.
    var mode: UInt32 = 0o100644
    var declaredSize: UInt32?

    init(_ name: String) {
        self.name = Array(name.utf8)
    }

    init(bytes: [UInt8]) {
        name = bytes
    }

    func with(_ change: (inout RawZip) -> Void) -> RawZip {
        var copy = self
        change(&copy)
        return copy
    }

    /// The part that is the same in front of the content and in the table of contents.
    private var header: Data {
        let size = UInt32(content.count)
        return .bytes(flags, UInt16(0), UInt16(0), UInt16(0x5C21)) // stored, 1 January 2026
            + .bytes(crc32(content), size, declaredSize ?? size) + .bytes(UInt16(name.count), UInt16(0))
    }

    static func file(_ entries: [RawZip]) -> Data {
        var file = Data(), directory = Data()
        for entry in entries {
            directory += .bytes(UInt32(0x0201_4B50)) + .bytes(UInt16(3 << 8 | 20), UInt16(20)) + entry.header
                + .bytes(UInt16(0), UInt16(0), UInt16(0)) + .bytes(entry.mode << 16, UInt32(file.count)) + entry.name
            file += .bytes(UInt32(0x0403_4B50)) + .bytes(UInt16(20)) + entry.header + entry.name + entry.content
        }
        let count = UInt16(entries.count)
        let end = Data.bytes(UInt32(0x0605_4B50)) + .bytes(UInt16(0), UInt16(0), count, count)
            + .bytes(UInt32(directory.count), UInt32(file.count)) + .bytes(UInt16(0))
        return file + directory + end
    }
}

extension Data {
    fileprivate static func bytes<Number: FixedWidthInteger>(_ numbers: Number...) -> Data {
        numbers.reduce(into: Data()) { data, number in
            Swift.withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) }
        }
    }
}
