import Foundation
import GRDB
import StorageCore

struct TagStore: Sendable {
    let database: any DatabaseWriter

    func all() throws -> [Tag] {
        try database.read { database in
            try Row.fetchAll(database, sql: "SELECT id, name, color FROM tag").compactMap { Tag(row: $0) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func create(named typed: String, color: TagColor) throws -> Tag {
        let name = try Self.validated(typed)
        return try unique(name) { database in
            try database.execute(sql: "INSERT INTO tag (name, color) VALUES (?, ?)", arguments: [name, color.rawValue])
            return Tag(id: database.lastInsertedRowID, name: name, color: color)
        }
    }

    func update(_ tag: Tag) throws {
        let name = try Self.validated(tag.name)
        try unique(name) { database in
            try database.execute(
                sql: "UPDATE tag SET name = ?, color = ? WHERE id = ?", arguments: [name, tag.color.rawValue, tag.id]
            )
        }
    }

    func delete(_ id: Tag.ID) throws {
        try database.write { database in
            try database.execute(sql: "DELETE FROM tag WHERE id = ?", arguments: [id])
        }
    }

    private static func validated(_ typed: String) throws -> String {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !name.isEmpty else { throw StorageError.invalidName }
        return name
    }

    private func unique<Value>(_ name: String, _ work: (Database) throws -> Value) throws -> Value {
        do {
            return try database.write(work)
        } catch let error as DatabaseError where error.resultCode == .SQLITE_CONSTRAINT {
            throw StorageError.nameTaken(name)
        }
    }
}
