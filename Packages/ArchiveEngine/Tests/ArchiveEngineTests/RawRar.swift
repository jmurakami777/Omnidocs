import Foundation

/// One block of a RAR file. Its checksum is made at the very end, so that a test can also damage what it protects.
struct RarBlock {
    var header: [UInt8]
    var content = Data()
    /// RAR 5 stores the whole checksum, older versions only half of it.
    let isRar5: Bool

    var data: Data {
        var bytes = Bytes()
        let checksum = crc32(Data(header))
        if isRar5 { bytes.add32(checksum) } else { bytes.add16(UInt16(truncatingIfNeeded: checksum)) }
        bytes.add(header)
        bytes.add(content)
        return bytes.data
    }
}

/// Puts small RAR files together byte by byte, also such that no proper tool would write. Nothing in them is
/// compressed. Made after the published description of the format; 7-Zip accepts the correct ones.
struct RawRar {
    enum Redirection: UInt64 {
        case unixLink = 1, windowsLink, junction, hardLink, copy
    }

    var name: [UInt8]
    var content = Data("x".utf8)
    var isFolder = false
    /// How Unix describes a file: its kind and who may use it.
    var mode: UInt32 = 0o100644
    var declaredSize: UInt64?
    var hasUnknownSize = false
    var checksum: UInt32?
    var modified: UInt32?
    /// Method and dictionary. 0 means stored.
    var compression: UInt64 = 0
    var redirection: Redirection?
    var target = ""
    /// For a file that lies in several parts.
    var beginsEarlier = false
    var goesOn = false

    init(_ name: String) {
        self.name = Array(name.utf8)
    }

    init(bytes: [UInt8]) {
        name = bytes
    }

    func with(_ change: (inout RawRar) -> Void) -> RawRar {
        var copy = self
        change(&copy)
        return copy
    }

    // MARK: Since RAR 5

    static func file(_ entries: [RawRar], isSolid: Bool = false, part: UInt64? = nil, hasNext: Bool = false) -> Data {
        file(blocks(entries, isSolid: isSolid, part: part, hasNext: hasNext))
    }

    static func file(_ blocks: [RarBlock]) -> Data {
        let isRar5 = blocks.first?.isRar5 ?? true
        let signature = Data("Rar!\u{1A}\u{07}".utf8) + Data(isRar5 ? [1, 0] : [0])
        return blocks.reduce(signature) { $0 + $1.data }
    }

    static func blocks(
        _ entries: [RawRar], isSolid: Bool = false, part: UInt64? = nil, hasNext: Bool = false
    ) -> [RarBlock] {
        var archive = number((part == nil ? 0 : part == 0 ? 1 : 3) | (isSolid ? 4 : 0))
        if let part, part > 0 { archive += number(part) }
        let start = block(1, fields: archive), end = block(5, fields: number(hasNext ? 1 : 0))
        return [start] + entries.map(\.block) + [end]
    }

    private var block: RarBlock {
        let content = isFolder || redirection != nil ? Data() : content
        var flags: UInt64 = isFolder ? 1 : 4
        if modified != nil { flags |= 2 }
        if hasUnknownSize { flags |= 8 }
        var fields = Self.number(flags)
        fields += Self.number(declaredSize ?? UInt64(content.count))
        fields += Self.number(UInt64(mode))
        if let modified { fields += Self.littleEndian(modified) }
        if !isFolder { fields += Self.littleEndian(checksum ?? crc32(content)) }
        fields += Self.number(compression) + Self.number(1) // made on Unix
        fields += Self.number(UInt64(name.count)) + name

        var extra: [UInt8] = []
        if let redirection {
            var record = Self.number(5) + Self.number(redirection.rawValue) + Self.number(0)
            record += Self.number(UInt64(target.utf8.count)) + Array(target.utf8)
            extra = Self.number(UInt64(record.count)) + record
        }
        let split: UInt64 = (beginsEarlier ? 8 : 0) | (goesOn ? 16 : 0)
        return Self.block(2, flags: split, fields: fields, extra: extra, content: content)
    }

    private static func block(
        _ type: UInt64, flags: UInt64 = 0, fields: [UInt8], extra: [UInt8] = [], content: Data? = nil
    ) -> RarBlock {
        var body = number(type) + number(flags | (extra.isEmpty ? 0 : 1) | (content == nil ? 0 : 2))
        if !extra.isEmpty { body += number(UInt64(extra.count)) }
        if let content { body += number(UInt64(content.count)) }
        body += fields + extra
        return RarBlock(header: number(UInt64(body.count)) + body, content: content ?? Data(), isRar5: true)
    }

    /// Seven bits in each byte. The eighth says whether another byte follows.
    private static func number(_ value: UInt64) -> [UInt8] {
        let low = UInt8(value & 0x7F)
        return value < 0x80 ? [low] : [low | 0x80] + number(value >> 7)
    }

    private static func littleEndian(_ value: UInt32) -> [UInt8] {
        withUnsafeBytes(of: value.littleEndian) { Array($0) }
    }

    // MARK: Before RAR 5

    /// The parts are called name.rar, name.r00, name.r01.
    static func oldFile(_ entries: [RawRar], part: Int? = nil, hasNext: Bool = false) -> Data {
        file(oldBlocks(entries, part: part, hasNext: hasNext))
    }

    static func oldBlocks(_ entries: [RawRar], part: Int? = nil, hasNext: Bool = false) -> [RarBlock] {
        let flags: UInt16 = part == nil ? 0 : part == 0 ? 0x0101 : 0x0001
        let start = oldBlock(0x73, flags: flags, fields: Data(count: 6))
        return [start] + entries.map(\.oldBlock) + [oldBlock(0x7B, flags: hasNext ? 0x4001 : 0x4000)]
    }

    private var oldBlock: RarBlock {
        let content = isFolder ? Data() : content
        var fields = Bytes()
        fields.add32(UInt32(content.count), UInt32(declaredSize ?? UInt64(content.count)))
        fields.add([3]) // made on Unix
        fields.add32(checksum ?? crc32(content), 0x5C21_0000) // 1 January 2026
        fields.add([20, 0x30]) // needs version 2.0, stored
        fields.add16(UInt16(name.count))
        fields.add32(mode)
        fields.add(name)
        let flags: UInt16 = 0x8000 | (beginsEarlier ? 1 : 0) | (goesOn ? 2 : 0) | (isFolder ? 0xE0 : 0)
        return Self.oldBlock(0x74, flags: flags, fields: fields.data, content: content)
    }

    private static func oldBlock(
        _ type: UInt8, flags: UInt16, fields: Data = Data(), content: Data = Data()
    ) -> RarBlock {
        var header = Bytes()
        header.add([type])
        header.add16(flags, UInt16(7 + fields.count))
        header.add(fields)
        return RarBlock(header: Array(header.data), content: content, isRar5: false)
    }
}
