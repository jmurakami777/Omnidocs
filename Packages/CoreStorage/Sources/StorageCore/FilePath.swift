import Foundation

/// The folder tree a file lives in: the app's own storage, or something the user picked in Files.
public enum Place: Hashable, Sendable {
    case workspace
    case outside(UUID)
}

extension Place: LosslessStringConvertible {
    private static let workspaceName = "workspace"

    public init?(_ description: String) {
        if description == Self.workspaceName {
            self = .workspace
        } else if let id = UUID(uuidString: description) {
            self = .outside(id)
        } else {
            return nil
        }
    }

    public var description: String {
        switch self {
        case .workspace: Self.workspaceName
        case .outside(let id): id.uuidString
        }
    }
}

extension Place: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let place = try Place(container.decode(String.self)) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown place")
        }
        self = place
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Where a file is, independent of the absolute folder, which iOS changes with every app update.
public struct FilePath: Hashable, Codable, Sendable {
    public let place: Place
    public let components: [String]

    public init(_ place: Place = .workspace, _ components: [String] = []) {
        self.place = place
        self.components = components
    }

    public init(_ place: Place, string: String) {
        // Not by characters: an accent at the start of a name forms one character with the slash before it.
        self.init(place, string.unicodeScalars.split(separator: "/").map { String($0) })
    }

    public var isRoot: Bool { components.isEmpty }
    public var name: String { components.last ?? "" }
    public var string: String { components.joined(separator: "/") }

    /// The form stored in the database. Accents and Korean letters exist in two binary forms;
    /// Swift treats them as equal, a database does not.
    public var key: String { string.precomposedStringWithCanonicalMapping }

    public var parent: FilePath? {
        isRoot ? nil : FilePath(place, components.dropLast())
    }

    public func appending(_ name: String) -> FilePath {
        FilePath(place, components + [name])
    }

    public func isInside(_ folder: FilePath) -> Bool {
        place == folder.place && components.count > folder.components.count
            && components.starts(with: folder.components)
    }

    /// The new path of this file after `old` became `new`. Nil if this file is not `old` or inside it.
    public func moved(from old: FilePath, to new: FilePath) -> FilePath? {
        guard self == old || isInside(old) else { return nil }
        return FilePath(new.place, new.components + components.dropFirst(old.components.count))
    }

    public func url(in root: URL) -> URL {
        components.reduce(root) { $0.appendingPathComponent($1) }
    }
}
