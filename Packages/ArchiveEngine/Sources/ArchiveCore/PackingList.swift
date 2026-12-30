import Foundation

/// Everything that belongs to the files and folders the user chose, in the order in which it is packed.
public struct PackingList: Sendable {
    public struct Item: Sendable {
        public let url: URL
        public let path: EntryPath
        public let isFolder: Bool
        public let size: Int64
        public let modified: Date
    }

    private static let chunkSize = 64 * 1024
    /// Windows puts these files everywhere, macOS those. Nobody misses them.
    private static let clutter: Set<String> = [".DS_Store", "Thumbs.db", "desktop.ini"]

    public private(set) var items: [Item] = []
    /// Links are left out: what they point to can lie anywhere, or be gone.
    public private(set) var links: [String] = []
    public var size: Int64 { items.reduce(0) { $0 + $1.size } }

    public init(_ sources: [URL]) throws {
        var taken = Set<String>()
        for source in sources {
            // Files from different folders can have the same name.
            let name = Self.portable(source.lastPathComponent)
            var path = try EntryPath(name), number = 1
            while !taken.insert(path.string.lowercased()).inserted {
                number += 1
                path = try EntryPath(EntryPath.numbered(name, number))
            }
            try add(source, at: path)
        }
    }

    private mutating func add(_ url: URL, at path: EntryPath) throws {
        try Task.checkCancellation()
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
            throw ArchiveError.cannotRead(url.lastPathComponent)
        }
        let type = attributes[.type] as? FileAttributeType
        guard type == .typeRegular || type == .typeDirectory else {
            links.append(path.string)
            return
        }
        let isFolder = type == .typeDirectory
        items.append(Item(
            url: url, path: path, isFolder: isFolder,
            size: isFolder ? 0 : (attributes[.size] as? NSNumber)?.int64Value ?? 0,
            modified: attributes[.modificationDate] as? Date ?? .now
        ))
        guard isFolder else { return }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else {
            throw ArchiveError.cannotRead(url.lastPathComponent)
        }
        for name in names.sorted() where !Self.clutter.contains(name) {
            try add(url.appendingPathComponent(name), at: path.appending(Self.portable(name)))
        }
    }

    /// Windows reads both signs as a part of the path, so they cannot stay inside a name.
    private static func portable(_ name: String) -> String {
        name.replacingOccurrences(of: "\\", with: "_").replacingOccurrences(of: ":", with: "_")
    }

    /// Reads a file in pieces, so that it never has to fit into the memory.
    public static func forEachChunk(of url: URL, _ consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw ArchiveError.cannotRead(url.lastPathComponent) }
        defer { close(descriptor) }
        var chunk = [UInt8](repeating: 0, count: chunkSize)
        while true {
            let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count >= 0 else { throw ArchiveError.cannotRead(url.lastPathComponent) }
            if count == 0 { return }
            try chunk.withUnsafeBytes { try consume(UnsafeRawBufferPointer(rebasing: $0.prefix(count))) }
        }
    }
}
