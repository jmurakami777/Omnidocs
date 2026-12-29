import Foundation

public enum TagColor: String, CaseIterable, Codable, Sendable {
    case red, orange, yellow, green, teal, blue, purple, gray
}

public struct Tag: Identifiable, Hashable, Codable, Sendable {
    public let id: Int64
    public let name: String
    public let color: TagColor

    public init(id: Int64, name: String, color: TagColor) {
        self.id = id
        self.name = name
        self.color = color
    }
}

/// What the user attached to a file and the file system cannot store.
public struct FileMarks: Equatable, Codable, Sendable {
    public let isFavourite: Bool
    public let tags: [Tag]
    /// What a screen remembers about the file. Lists leave it out.
    public let memory: Data?

    public init(isFavourite: Bool = false, tags: [Tag] = [], memory: Data? = nil) {
        self.isFavourite = isFavourite
        self.tags = tags
        self.memory = memory
    }

    public static let none = FileMarks()
}

/// One line in a file list.
public struct FileItem: Identifiable, Hashable, Sendable {
    public let path: FilePath
    public let kind: FileKind
    public let size: Int64
    public let modified: Date?
    public let created: Date?
    /// False for a file that is still in the cloud.
    public let isDownloaded: Bool
    public let isFavourite: Bool
    public let tags: [Tag]

    public init(
        path: FilePath,
        kind: FileKind,
        size: Int64 = 0,
        modified: Date? = nil,
        created: Date? = nil,
        isDownloaded: Bool = true,
        marks: FileMarks = .none
    ) {
        self.path = path
        self.kind = kind
        self.size = size
        self.modified = modified
        self.created = created
        self.isDownloaded = isDownloaded
        isFavourite = marks.isFavourite
        tags = marks.tags
    }

    public var id: FilePath { path }
    public var name: String { path.name }
    public var isFolder: Bool { kind == .folder }
}
