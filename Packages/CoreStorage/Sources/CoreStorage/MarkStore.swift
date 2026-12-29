import Foundation
import GRDB
import StorageCore

/// Tags, favourites, "last opened" and what screens remember. A file without any of these has no row.
struct MarkStore: Sendable {
    private static let recentLimit = 50

    let database: any DatabaseWriter

    // MARK: Reading

    func marks(for paths: [FilePath]) throws -> [FilePath: FileMarks] {
        let places = Dictionary(grouping: paths, by: \.place)
        return try database.read { database in
            try places.reduce(into: [:]) { result, group in
                let keys = try String(decoding: JSONEncoder().encode(group.value.map(\.key)), as: UTF8.self)
                let found = try Self.files(
                    in: database,
                    where: "file.place = ? AND file.path IN (SELECT value FROM json_each(?))",
                    [group.key.description, keys]
                )
                for file in found { result[file.path] = file.marks }
            }
        }
    }

    /// All marks of one item and, for a folder, of everything inside it.
    func marks(inside path: FilePath) throws -> [FilePath: FileMarks] {
        try database.read { database in
            let tree = Subtree(path)
            let found = try Self.files(in: database, where: tree.condition, tree.arguments)
            let rows = try Row.fetchAll(
                database, sql: "SELECT path, memory FROM file WHERE memory IS NOT NULL AND \(tree.condition)",
                arguments: tree.arguments
            )
            let memories = Dictionary(uniqueKeysWithValues: rows.map { row -> (FilePath, Data) in
                (FilePath(path.place, string: row["path"]), row["memory"])
            })
            return Dictionary(uniqueKeysWithValues: found.map { file in
                let marks = file.marks
                return (file.path, FileMarks(
                    isFavourite: marks.isFavourite, tags: marks.tags, memory: memories[file.path]
                ))
            })
        }
    }

    func memory(of path: FilePath) throws -> Data? {
        try database.read { database in
            try Data.fetchOne(
                database, sql: "SELECT memory FROM file WHERE place = ? AND path = ?",
                arguments: [path.place.description, path.key]
            )
        }
    }

    func paths(in collection: FileCollection) throws -> [FilePath] {
        try database.read { database in
            let found = switch collection {
            case .favourites:
                try Self.files(in: database, where: "file.isFavourite")
            case .tag(let id):
                try Self.files(
                    in: database, where: "file.id IN (SELECT fileId FROM fileTag WHERE tagId = ?)", [id]
                )
            case .recents:
                try Self.files(in: database, where: "file.opened IS NOT NULL", order: "file.opened DESC")
            }
            return found.map { $0.path }
        }
    }

    private static func files(
        in database: Database, where condition: String, _ arguments: StatementArguments = [],
        order: String = "file.path"
    ) throws -> [(path: FilePath, marks: FileMarks)] {
        // Both SQL fragments are constants of this file. Values only ever go into `arguments`.
        let rows = try Row.fetchAll(database, sql: """
            SELECT file.id, file.place, file.path, file.isFavourite, tag.id AS tagId, tag.name, tag.color
            FROM file
            LEFT JOIN fileTag ON fileTag.fileId = file.id
            LEFT JOIN tag ON tag.id = fileTag.tagId
            WHERE \(condition)
            ORDER BY \(order), file.id, tag.name
            """, arguments: arguments)

        var files: [(id: Int64, path: FilePath, isFavourite: Bool, tags: [Tag])] = []
        for row in rows {
            let id: Int64 = row["id"]
            if files.last?.id != id, let place = Place(row["place"] as String) {
                files.append((id, FilePath(place, string: row["path"]), row["isFavourite"], []))
            }
            if files.last?.id == id, let tag = Tag(row: row, id: "tagId") {
                files[files.count - 1].tags.append(tag)
            }
        }
        return files.map { ($0.path, FileMarks(isFavourite: $0.isFavourite, tags: $0.tags)) }
    }

    // MARK: Writing

    func setFavourite(_ isFavourite: Bool, for files: [FilePath: FolderEntry]) throws {
        try database.write { database in
            for (path, entry) in files {
                let id = try Self.row(for: path, entry, in: database)
                try database.execute(sql: "UPDATE file SET isFavourite = ? WHERE id = ?", arguments: [isFavourite, id])
            }
            try Self.removeUnmarked(in: database)
        }
    }

    func setTag(_ tag: Tag.ID, on files: [FilePath: FolderEntry], isOn: Bool) throws {
        try database.write { database in
            for (path, entry) in files {
                let id = try Self.row(for: path, entry, in: database)
                let sql = isOn
                    ? "INSERT OR IGNORE INTO fileTag (fileId, tagId) VALUES (?, ?)"
                    : "DELETE FROM fileTag WHERE fileId = ? AND tagId = ?"
                try database.execute(sql: sql, arguments: [id, tag])
            }
            try Self.removeUnmarked(in: database)
        }
    }

    func remember(_ memory: Data?, for path: FilePath, _ entry: FolderEntry) throws {
        try database.write { database in
            let id = try Self.row(for: path, entry, in: database)
            try database.execute(sql: "UPDATE file SET memory = ? WHERE id = ?", arguments: [memory, id])
            try Self.removeUnmarked(in: database)
        }
    }

    /// A saved file is a new one for the file system. Its marks stay with it.
    func update(_ path: FilePath, to entry: FolderEntry) throws {
        try database.write { database in
            try database.execute(
                sql: "UPDATE file SET number = ?, created = ? WHERE place = ? AND path = ?",
                arguments: [
                    Int64(bitPattern: entry.number), entry.created?.timeIntervalSince1970,
                    path.place.description, path.key,
                ]
            )
        }
    }

    func markOpened(_ path: FilePath, _ entry: FolderEntry, now: Date = .now) throws {
        try database.write { database in
            let id = try Self.row(for: path, entry, in: database)
            try database.execute(
                sql: "UPDATE file SET opened = ? WHERE id = ?", arguments: [now.timeIntervalSince1970, id]
            )
            // Older files leave the list, but keep their tags.
            try database.execute(sql: """
                UPDATE file SET opened = NULL WHERE opened IS NOT NULL AND id NOT IN (
                    SELECT id FROM file WHERE opened IS NOT NULL ORDER BY opened DESC LIMIT ?
                )
                """, arguments: [Self.recentLimit])
            try Self.removeUnmarked(in: database)
        }
    }

    /// Follows a file or a folder with everything in it to its new path.
    func move(from old: FilePath, to new: FilePath) throws {
        guard old != new else { return }
        let source = Subtree(old), target = Subtree(new)
        try database.write { database in
            // Nothing was at the new path a moment ago, so whatever is known about it is out of date.
            try database.execute(sql: "DELETE FROM file WHERE \(target.condition)", arguments: target.arguments)
            try database.execute(
                sql: "UPDATE file SET place = ?, path = ? || substr(path, length(?) + 1) WHERE \(source.condition)",
                arguments: [new.place.description, new.key, old.key] + source.arguments
            )
        }
    }

    func remove(_ path: FilePath) throws {
        try database.write { database in
            let tree = Subtree(path)
            try database.execute(sql: "DELETE FROM file WHERE \(tree.condition)", arguments: tree.arguments)
        }
    }

    /// Gives restored files their marks back. A tag that was deleted in the meantime is created again.
    func restore(_ marks: [FilePath: FileMarks], on files: [FilePath: FolderEntry]) throws {
        try database.write { database in
            for (path, marks) in marks {
                guard let entry = files[path] else { continue }
                let id = try Self.row(for: path, entry, in: database)
                try database.execute(
                    sql: "UPDATE file SET isFavourite = ?, memory = ? WHERE id = ?",
                    arguments: [marks.isFavourite, marks.memory, id]
                )
                for tag in marks.tags {
                    try database.execute(
                        sql: "INSERT OR IGNORE INTO tag (name, color) VALUES (?, ?)",
                        arguments: [tag.name, tag.color.rawValue]
                    )
                    try database.execute(sql: """
                        INSERT OR IGNORE INTO fileTag (fileId, tagId) SELECT ?, id FROM tag WHERE name = ?
                        """, arguments: [id, tag.name])
                }
            }
            try Self.removeUnmarked(in: database)
        }
    }

    // MARK: Changes made by other apps

    /// All files below the folder that carry something.
    func known(in folder: FilePath) throws -> [KnownFile] {
        let tree = Subtree(folder)
        let files = try database.read { database in
            try Row.fetchAll(
                database, sql: "SELECT id, path, number, created FROM file WHERE \(tree.condition)",
                arguments: tree.arguments
            ).map { row in
                KnownFile(
                    id: row["id"],
                    path: FilePath(folder.place, string: row["path"]),
                    number: UInt64(bitPattern: row["number"]),
                    created: (row["created"] as Double?).map(Date.init(timeIntervalSince1970:))
                )
            }
        }
        return files.filter { $0.path.isInside(folder) }
    }

    func apply(_ changes: Reconciliation) throws {
        try database.write { database in
            for id in changes.displaced.union(changes.missing) {
                try database.execute(sql: "DELETE FROM file WHERE id = ?", arguments: [id])
            }
            for (id, entry) in changes.replaced {
                try database.execute(
                    sql: "UPDATE file SET number = ?, created = ? WHERE id = ?",
                    arguments: [Int64(bitPattern: entry.number), entry.created?.timeIntervalSince1970, id]
                )
            }
            // Two files may have swapped their names. A step in between keeps every path unique.
            for id in changes.moved.keys {
                try database.execute(sql: "UPDATE file SET path = '/' || id WHERE id = ?", arguments: [id])
            }
            for (id, path) in changes.moved {
                try database.execute(sql: "UPDATE file SET path = ? WHERE id = ?", arguments: [path.key, id])
            }
        }
    }

    // MARK: Helpers

    /// The row of a file, created if there is none yet.
    private static func row(for path: FilePath, _ entry: FolderEntry, in database: Database) throws -> Int64 {
        let place = path.place.description
        try database.execute(sql: """
            INSERT INTO file (place, path, number, created) VALUES (?, ?, ?, ?)
            ON CONFLICT (place, path) DO UPDATE SET number = excluded.number, created = excluded.created
            """, arguments: [
                place, path.key, Int64(bitPattern: entry.number), entry.created?.timeIntervalSince1970,
            ])
        let id = try Int64.fetchOne(
            database, sql: "SELECT id FROM file WHERE place = ? AND path = ?", arguments: [place, path.key]
        )
        guard let id else { throw StorageError.failed(path.name) }
        return id
    }

    private static func removeUnmarked(in database: Database) throws {
        try database.execute(sql: """
            DELETE FROM file WHERE NOT isFavourite AND opened IS NULL AND memory IS NULL
                AND NOT EXISTS (SELECT 1 FROM fileTag WHERE fileId = file.id)
            """)
    }
}

extension Tag {
    init?(row: Row, id column: String = "id") {
        guard let id: Int64 = row[column] else { return nil }
        self.init(id: id, name: row["name"], color: TagColor(rawValue: row["color"]) ?? .gray)
    }
}
