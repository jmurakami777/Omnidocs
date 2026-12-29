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
    /// Another known file now has its path.
    public let displaced: Set<Int64>
    /// Found nowhere.
    public let missing: Set<Int64>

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
        var displaced = Set<Int64>(), missing = Set<Int64>()
        for file in unclear {
            guard let entry = scan.files[file.path] else {
                if scan.isComplete { missing.insert(file.id) }
                continue
            }
            if taken.insert(file.path).inserted {
                replaced[file.id] = entry
            } else {
                displaced.insert(file.id)
            }
        }
        self.init(moved: moved, replaced: replaced, displaced: displaced, missing: missing)
    }

    private init(
        moved: [Int64: FilePath], replaced: [Int64: FolderEntry], displaced: Set<Int64>, missing: Set<Int64>
    ) {
        self.moved = moved
        self.replaced = replaced
        self.displaced = displaced
        self.missing = missing
    }

    /// While one folder after the other is read, another app can move a file from a folder that is still
    /// to come into one that is already done. So only a file that is missing twice in a row is gone.
    public func confirmed(by second: Reconciliation) -> Reconciliation {
        Reconciliation(
            moved: second.moved, replaced: second.replaced,
            displaced: second.displaced, missing: missing.intersection(second.missing)
        )
    }

    private static func isSame(_ left: Date?, _ right: Date?) -> Bool {
        guard let left, let right else { return left == nil && right == nil }
        return abs(left.timeIntervalSince(right)) < dateTolerance
    }
}
