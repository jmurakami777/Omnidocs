import Foundation

/// A file that carries tags, a star or an index entry, as last seen.
public struct KnownFile: Equatable, Sendable {
    public let id: Int64
    public let path: FilePath
    public let number: UInt64
    public let created: Date?

    public init(id: Int64, path: FilePath, number: UInt64, created: Date?) {
        self.id = id
        self.path = path
        self.number = number
        self.created = created
    }
}

/// Finds files again that were renamed, moved or deleted in the Files app while OmniDocs was not looking.
public struct Reconciliation: Equatable, Sendable {
    public let moved: [Int64: FilePath]
    /// Same path, different file: another app saved a new version. Its marks stay.
    public let replaced: [Int64: FolderEntry]
    public let gone: Set<Int64>

    /// Dates lose their fractions in the database.
    private static let dateTolerance: TimeInterval = 1

    public init(known: [KnownFile], scan: Scan) {
        let paths = Dictionary(scan.files.map { ($0.value.number, $0.key) }, uniquingKeysWith: { first, _ in first })
        var taken = Set<FilePath>()
        var moved: [Int64: FilePath] = [:]
        var unclear: [KnownFile] = []
        for file in known {
            // The number alone is not enough: the file system gives it to a new file after a deletion.
            guard let path = paths[file.number], let entry = scan.files[path],
                  Self.isSame(entry.created, file.created), taken.insert(path).inserted
            else {
                unclear.append(file)
                continue
            }
            if path != file.path { moved[file.id] = path }
        }

        var replaced: [Int64: FolderEntry] = [:]
        var gone = Set<Int64>()
        for file in unclear {
            guard let entry = scan.files[file.path] else {
                if scan.isComplete { gone.insert(file.id) }
                continue
            }
            if taken.insert(file.path).inserted {
                replaced[file.id] = entry
            } else {
                gone.insert(file.id)
            }
        }
        self.moved = moved
        self.replaced = replaced
        self.gone = gone
    }

    private static func isSame(_ left: Date?, _ right: Date?) -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        return abs(left.timeIntervalSince(right)) < dateTolerance
    }
}
