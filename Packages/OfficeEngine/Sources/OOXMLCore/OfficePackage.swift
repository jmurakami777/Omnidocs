import Foundation
import ZIPFoundation

/// A Word, Excel or PowerPoint file: a ZIP archive with many parts. Only parts that were changed are written
/// anew, all others stay as they are.
public struct OfficePackage: Sendable {
    /// More than any real file needs. A small archive can hide an endless one.
    public struct Limits: Sendable {
        public let parts: Int
        public let partSize: Int
        public let totalSize: Int

        public init(parts: Int = 20_000, partSize: Int = 512 << 20, totalSize: Int = 4 << 30) {
            self.parts = parts
            self.partSize = partSize
            self.totalSize = totalSize
        }
    }

    private enum Change: Sendable {
        case data(Data)
        case removed
    }

    private let file: URL?
    /// What the archive calls its parts.
    private let entries: [PartName: String]
    private var changes: [PartName: Change] = [:]
    private var types: ContentTypes
    private var relationships: [PartName: Relationships] = [:]

    /// In bytes. In memory a tree is many times larger. The rows of a sheet and pictures are no trees.
    private static let largestTree = 128 << 20
    private static let contentTypes = PartName("/[Content_Types].xml")

    /// An empty file.
    public init() {
        file = nil
        entries = [:]
        types = ContentTypes()
    }

    /// The file must stay where it is, because its parts are read when they are needed.
    public init(_ file: URL, limits: Limits = Limits()) throws(OfficeError) {
        let archive = try Self.archive(at: file)
        var entries: [PartName: String] = [:], total = 0
        for entry in archive where entry.type == .file {
            let (size, isTooLarge) = total.addingReportingOverflow(Int(clamping: entry.uncompressedSize))
            guard !isTooLarge, size <= limits.totalSize, entry.uncompressedSize <= limits.partSize,
                  entries.count < limits.parts else { throw .tooLarge }
            total = size
            // The first one counts, as in Office.
            let name = PartName(entry.path.replacing("\\", with: "/"))
            if entries[name] == nil { entries[name] = entry.path }
        }
        self.file = file
        self.entries = entries
        types = ContentTypes()
        guard let data = try data(of: Self.contentTypes) else { throw .otherFormat }
        types = try ContentTypes(data)
    }

    /// Whether somebody has written this part since the file was opened.
    public func isChanged(_ part: PartName) -> Bool { changes[part] != nil }

    private static func archive(at file: URL) throws(OfficeError) -> Archive {
        do {
            return try Archive(url: file, accessMode: .read)
        } catch {
            throw reason(for: file)
        }
    }

    /// Why a file is no ZIP archive.
    private static func reason(for file: URL) -> OfficeError {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return .damaged }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: 1 << 20) else { return .damaged }
        guard start.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) else {
            return start.starts(with: Data("PK".utf8)) ? .damaged : .otherFormat
        }
        // A protected file lies in a container of the old format.
        let sign = Data("EncryptedPackage".utf8.flatMap { [$0, 0] })
        let end = (try? handle.seekToEnd()).flatMap { size in
            try? handle.seek(toOffset: size > 1 << 20 ? size - 1 << 20 : 0)
            return try? handle.read(upToCount: 1 << 20)
        } ?? Data()
        return start.range(of: sign) != nil || end.range(of: sign) != nil ? .passwordProtected : .oldFormat
    }

    // MARK: Parts

    public var names: [PartName] {
        let kept = entries.keys.filter { changes[$0] == nil }
        let new = changes.compactMap { if case .data = $0.value { $0.key } else { nil } }
        return (kept + new).filter { $0 != Self.contentTypes }.sorted()
    }

    public func contains(_ part: PartName) -> Bool {
        switch changes[part] {
        case .data: true
        case .removed: false
        case nil: entries[part] != nil
        }
    }

    /// Nil when there is no such part.
    public func data(of part: PartName) throws(OfficeError) -> Data? {
        switch changes[part] {
        case .data(let data): return data
        case .removed: return nil
        case nil: break
        }
        guard let file, let path = entries[part] else { return nil }
        let archive = try Self.archive(at: file)
        guard let entry = archive[path] else { throw .damaged }
        return try Self.data(of: entry, in: archive)
    }

    /// Reads many parts on one way through the archive. Looking for each of them would take very long.
    /// - Parameters:
    ///   - limit: in bytes, for all of them together.
    ///   - isWanted: is asked for every part.
    public func parts(
        limit: Int = .max, where isWanted: (PartName) -> Bool
    ) throws(OfficeError) -> [PartName: Data] {
        var parts: [PartName: Data] = [:]
        for case (let name, .data(let data)) in changes where isWanted(name) { parts[name] = data }
        guard let file else { return parts }
        let wanted = Set(entries.keys.filter { changes[$0] == nil && isWanted($0) })
        if wanted.isEmpty { return parts }
        let archive = try Self.archive(at: file)
        var total = 0
        for entry in archive where entry.type == .file {
            let name = PartName(entry.path.replacing("\\", with: "/"))
            guard wanted.contains(name), parts[name] == nil else { continue }
            let data = try Self.data(of: entry, in: archive)
            total += data.count
            guard total <= limit else { throw .tooLarge }
            parts[name] = data
        }
        return parts
    }

    private static func data(of entry: Entry, in archive: Archive) throws(OfficeError) -> Data {
        var data = Data()
        data.reserveCapacity(Int(clamping: entry.uncompressedSize))
        let limit = entry.uncompressedSize
        do {
            _ = try archive.extract(entry) { piece in
                // The size in the list of the archive can be a lie.
                guard UInt64(data.count + piece.count) <= limit else { throw OfficeError.damaged }
                data.append(piece)
            }
        } catch {
            throw .damaged
        }
        return data
    }

    public func xml(of part: PartName) throws(OfficeError) -> XMLElement? {
        guard let data = try data(of: part) else { return nil }
        guard data.count <= Self.largestTree else { throw .tooLarge }
        do {
            return try XMLElement(data)
        } catch {
            throw OfficeError(error)
        }
    }

    /// Changes a part, or adds one.
    /// - Parameter type: needed for a new part. The list of types has a rule for common file endings.
    public mutating func set(_ data: Data, for part: PartName, type: String? = nil) {
        changes[part] = .data(data)
        if let type { types.set(type, for: part) }
    }

    public mutating func set(_ xml: XMLElement, for part: PartName, type: String? = nil) {
        set(xml.data, for: part, type: type)
    }

    /// Also removes what the part refers to by itself. The parts that it refers to stay.
    public mutating func remove(_ part: PartName) {
        changes[part] = .removed
        changes[part.relationships] = .removed
        relationships[part] = nil
        types.remove(part)
    }

    public func type(of part: PartName) -> String? { types.type(of: part) }

    /// One rule for all parts with this ending, such as "json".
    public mutating func setType(_ type: String, forEnding ending: String) {
        types.set(type, forEnding: ending.lowercased())
    }

    /// A name that is still free, such as "/word/media/image7.png" for "/word/media/image" and "png".
    public func freeName(_ start: String, _ fileExtension: String) -> PartName {
        var number = 1
        while contains(PartName("\(start)\(number).\(fileExtension)")) { number += 1 }
        return PartName("\(start)\(number).\(fileExtension)")
    }

    // MARK: Relationships

    /// Nil stands for the file as a whole.
    public func relationships(of part: PartName?) throws(OfficeError) -> Relationships {
        let place = Self.place(of: part)
        if let known = relationships[place] { return known }
        guard let xml = try xml(of: place) else { return Relationships(of: part) }
        return Relationships(xml, of: part)
    }

    public mutating func set(_ relationships: Relationships, of part: PartName?) {
        let place = Self.place(of: part)
        self.relationships[place] = relationships
        if relationships.all.isEmpty {
            changes[place] = .removed
        } else {
            set(relationships.xml, for: place)
        }
    }

    private static func place(of part: PartName?) -> PartName { part?.relationships ?? PartName("/_rels/.rels") }

    /// The part that everything else hangs on, and its type.
    public func mainPart() throws(OfficeError) -> (name: PartName, type: String) {
        guard let name = try relationships(of: nil).first("officeDocument")?.part, contains(name),
              let type = type(of: name) else { throw .otherFormat }
        return (name, type)
    }

    // MARK: Writing

    /// Writes the complete file. `target` must not exist yet, and it is gone again when something fails.
    public func write(to target: URL) throws(OfficeError) {
        do {
            if let file { try FileManager.default.copyItem(at: file, to: target) }
            let archive = try Archive(url: target, accessMode: file == nil ? .create : .update)
            var parts = changes
            if types.isChanged || file == nil { parts[Self.contentTypes] = .data(types.xml.data) }
            for name in parts.keys.sorted() {
                try Task.checkCancellation()
                if let path = entries[name], let entry = archive[path] { try archive.remove(entry) }
                guard case .data(let data) = parts[name] else { continue }
                let path = entries[name] ?? String(name.path.dropFirst())
                try archive.addEntry(
                    with: path, type: .file, uncompressedSize: Int64(data.count),
                    compressionMethod: Self.isPacked(name) ? .none : .deflate
                ) { start, size in
                    data.subdata(in: Int(start)..<Int(start) + size)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw (error as NSError).code == CocoaError.fileWriteOutOfSpace.rawValue ? .noSpace : .cannotWrite
        }
    }

    /// Pictures and films do not get smaller.
    private static func isPacked(_ part: PartName) -> Bool {
        ["png", "jpg", "jpeg", "gif", "heic", "mp4", "m4a", "mp3", "mov"].contains(part.fileExtension)
    }
}
