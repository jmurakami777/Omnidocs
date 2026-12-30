import OOXMLCore

/// The container that Office used before 2007: a small file system with sectors, a table that chains them, and a
/// list of names. Nothing in it is trusted.
struct CompoundFile {
    private static let sign: [UInt8] = [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]
    /// Greater numbers are signs for "free" and "the end".
    private static let lastSector: UInt32 = 0xFFFF_FFFA
    private static let entrySize = 128

    private struct Entry {
        let name: String
        let kind: UInt8
        let start: UInt32
        let size: Int
    }

    private let bytes: [UInt8]
    private let sectorSize, smallSectorSize, smallLimit: Int
    private var table: [UInt32] = [], smallTable: [UInt32] = []
    private var entries: [Entry] = []

    init(_ bytes: [UInt8]) throws(OfficeError) {
        guard bytes.starts(with: Self.sign), bytes.count >= 512 else { throw .otherFormat }
        self.bytes = bytes
        let shift = bytes.number16(30), smallShift = bytes.number16(32)
        guard (7...16).contains(shift), (2...shift).contains(smallShift) else { throw .damaged }
        (sectorSize, smallSectorSize) = (1 << shift, 1 << smallShift)
        smallLimit = Int(bytes.number32(56))

        var places = (0..<109).map { bytes.number32(76 + $0 * 4) }
        var next = bytes.number32(68), rounds = 0
        while next < Self.lastSector, rounds <= bytes.count / sectorSize {
            guard let sector = sector(next) else { throw .damaged }
            let numbers = sector.numbers32
            places += numbers.dropLast()
            next = numbers.last ?? .max
            rounds += 1
        }
        // More than one number for each sector would be waste.
        for place in places where place < Self.lastSector && table.count <= bytes.count / sectorSize {
            guard let sector = sector(place) else { throw .damaged }
            table += sector.numbers32
        }
        smallTable = chain(from: bytes.number32(60)).numbers32
        let list = chain(from: bytes.number32(48))
        entries = stride(from: 0, to: list.count - Self.entrySize + 1, by: Self.entrySize).map { start in
            let entry = Array(list[start..<start + Self.entrySize]), length = min(entry.number16(64), 64)
            let letters = (0..<max(length / 2 - 1, 0)).map { UInt16(entry.number16($0 * 2)) }
            return Entry(
                name: String(decoding: letters, as: UTF16.self), kind: entry[66], start: entry.number32(116),
                size: Int(entry.number32(120))
            )
        }
    }

    /// The content of the first stream with one of these names.
    func stream(_ names: String...) -> [UInt8]? {
        let entry = names.lazy.compactMap { name in
            entries.first { $0.kind == 2 && $0.name.lowercased() == name.lowercased() }
        }.first
        guard let entry else { return nil }
        guard entry.size < smallLimit else { return Array(chain(from: entry.start).prefix(entry.size)) }
        // Small streams share the one of the first entry.
        guard let root = entries.first(where: { $0.kind == 5 }) else { return nil }
        let all = chain(from: root.start)
        var content: [UInt8] = [], next = entry.start
        // The size is only a claim, and the chain can go in circles.
        while next < Self.lastSector, content.count < min(entry.size, all.count) {
            let start = Int(next) * smallSectorSize
            guard start < all.count, Int(next) < smallTable.count else { break }
            content += all[start..<min(start + smallSectorSize, all.count)]
            next = smallTable[Int(next)]
        }
        return Array(content.prefix(entry.size))
    }

    /// The last one of a file can be shorter.
    private func sector(_ number: UInt32) -> [UInt8]? {
        let start = (Int(number) + 1) * sectorSize
        return start < bytes.count ? Array(bytes[start..<min(start + sectorSize, bytes.count)]) : nil
    }

    private func chain(from first: UInt32) -> [UInt8] {
        var content: [UInt8] = [], next = first
        // A chain that is longer than the file goes in circles.
        while next < Self.lastSector, content.count < bytes.count, let sector = sector(next) {
            content += sector
            guard Int(next) < table.count else { break }
            next = table[Int(next)]
        }
        return content
    }
}

/// Numbers with the lowest byte first. What lies outside counts as 0.
extension [UInt8] {
    func number16(_ place: Int) -> Int {
        guard place >= 0, place + 1 < count else { return 0 }
        return Int(self[place]) | Int(self[place + 1]) << 8
    }

    func number32(_ place: Int) -> UInt32 {
        UInt32(number16(place)) | UInt32(number16(place + 2)) << 16
    }

    func double(_ place: Int) -> Double {
        Double(bitPattern: UInt64(number32(place)) | UInt64(number32(place + 4)) << 32)
    }

    fileprivate var numbers32: [UInt32] { stride(from: 0, to: count - 3, by: 4).map { number32($0) } }
}
