import Foundation

public struct ArchiveEntry: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case file, folder, link
    }

    public enum Protection: Equatable, Sendable {
        case none
        /// The old ZIP encryption. It can be broken and is never used for new archives.
        case zipCrypto
        case aes(bits: Int)
        case rar
    }

    /// Position inside the archive. Paths are not unique, positions are.
    public let id: Int64
    /// The path exactly as stored. Pass it through `EntryPath` before writing anything to disk.
    public let path: String
    public let kind: Kind
    public let size: Int64
    public let packedSize: Int64
    public let modified: Date?
    public let protection: Protection

    public init(
        id: Int64,
        path: String,
        kind: Kind,
        size: Int64,
        packedSize: Int64,
        modified: Date?,
        protection: Protection
    ) {
        self.id = id
        self.path = path
        self.kind = kind
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.protection = protection
    }

    public func named(_ path: String) -> ArchiveEntry {
        ArchiveEntry(
            id: id, path: path, kind: kind, size: size, packedSize: packedSize, modified: modified,
            protection: protection
        )
    }
}
