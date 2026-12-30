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

    static func file(_ entries: [RawZip]) -> Data {
        var file = Bytes(), directory = Bytes()
        for entry in entries {
            let position = UInt32(file.data.count)
            directory.add32(0x0201_4B50)
            directory.add16(3 << 8 | 20, 20) // made on Unix, needs version 2.0
            entry.addDescription(to: &directory)
            directory.add16(0, 0, 0)
            directory.add32(entry.mode << 16, position)
            directory.add(entry.name)

            file.add32(0x0403_4B50)
            file.add16(20)
            entry.addDescription(to: &file)
            file.add(entry.name)
            file.add(entry.content)
        }
        let start = UInt32(file.data.count), count = UInt16(entries.count)
        file.add(directory.data)
        file.add32(0x0605_4B50)
        file.add16(0, 0, count, count)
        file.add32(UInt32(directory.data.count), start)
        file.add16(0)
        return file.data
    }

    /// The part that is the same in front of the content and in the table of contents.
    private func addDescription(to bytes: inout Bytes) {
        let size = UInt32(content.count)
        bytes.add16(flags, 0, 0, 0x5C21) // stored, 1 January 2026
        bytes.add32(crc32(content), size, declaredSize ?? size)
        bytes.add16(UInt16(name.count), 0)
    }
}

/// Numbers in ZIP files start with the lowest byte.
private struct Bytes {
    private(set) var data = Data()

    mutating func add16(_ numbers: UInt16...) {
        for number in numbers { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
    }

    mutating func add32(_ numbers: UInt32...) {
        for number in numbers { withUnsafeBytes(of: number.littleEndian) { data.append(contentsOf: $0) } }
    }

    mutating func add(_ bytes: some Sequence<UInt8>) {
        data.append(contentsOf: bytes)
    }
}
