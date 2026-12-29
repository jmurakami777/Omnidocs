import Foundation
import GRDB
import StorageCore
import Synchronization

/// Folders and files outside the app that the user gave access to.
final class PlaceStore: Sendable {
    private let database: any DatabaseWriter
    /// Access stays open while the app runs, because any window may need it at any time.
    private let opened = Mutex<[UUID: URL]>([:])

    init(database: any DatabaseWriter) {
        self.database = database
    }

    func all() throws -> [OutsidePlace] {
        try database.read { database in
            try Row.fetchAll(database, sql: "SELECT id, name, isFolder FROM place ORDER BY name").compactMap(Self.place)
        }
    }

    func add(_ url: URL) throws -> OutsidePlace {
        let known = try all().first { place in
            guard let other = try? self.url(of: place.id) else { return false }
            return other.isSameFile(as: url)
        }
        if let known { return known }

        let (isFolder, bookmark) = try url.withAccess {
            try (FileOperations.isFolder(url), Bookmark.create(for: url))
        }
        let place = OutsidePlace(id: UUID(), name: url.lastPathComponent, isFolder: isFolder)
        try database.write { database in
            try database.execute(
                sql: "INSERT INTO place (id, name, isFolder, bookmark) VALUES (?, ?, ?, ?)",
                arguments: [place.id.uuidString, place.name, place.isFolder, bookmark]
            )
        }
        return place
    }

    func remove(_ id: OutsidePlace.ID) throws {
        try database.write { database in
            try database.execute(sql: "DELETE FROM place WHERE id = ?", arguments: [id.uuidString])
        }
        opened.withLock { $0.removeValue(forKey: id) }?.stopAccessingSecurityScopedResource()
    }

    func isFile(_ place: Place) throws -> Bool {
        guard case .outside(let id) = place else { return false }
        return try database.read { database in
            try Bool.fetchOne(
                database, sql: "SELECT NOT isFolder FROM place WHERE id = ?", arguments: [id.uuidString]
            ) ?? false
        }
    }

    /// A single file is a place of its own, which ends when the file is gone.
    func removeFile(_ place: Place) throws {
        if case .outside(let id) = place, try isFile(place) { try remove(id) }
    }

    /// The picked folder or file itself, with access granted.
    func url(of id: OutsidePlace.ID) throws -> URL {
        if let url = opened.withLock({ $0[id] }) { return url }

        let row = try database.read { database in
            try Row.fetchOne(
                database, sql: "SELECT id, name, isFolder, bookmark FROM place WHERE id = ?", arguments: [id.uuidString]
            )
        }
        guard let row, let place = Self.place(row) else { throw StorageError.notFound("") }
        guard let (url, isStale) = try? Bookmark.resolve(row["bookmark"]) else {
            throw StorageError.noAccess(place.name)
        }
        // Returns false for places that need no permission. Real problems show when the file is read.
        _ = url.startAccessingSecurityScopedResource()
        if isStale || url.lastPathComponent != place.name {
            try update(place, url)
        }
        opened.withLock { $0[id] = url }
        return url
    }

    /// The folder that paths in this place start from.
    func root(of id: OutsidePlace.ID) throws -> URL {
        let url = try url(of: id)
        return FileOperations.isFolder(url) ? url : url.deletingLastPathComponent()
    }

    private func update(_ place: OutsidePlace, _ url: URL) throws {
        let bookmark = try? Bookmark.create(for: url)
        try database.write { database in
            try database.execute(
                sql: "UPDATE place SET name = ?, bookmark = coalesce(?, bookmark) WHERE id = ?",
                arguments: [url.lastPathComponent, bookmark, place.id.uuidString]
            )
        }
        guard !place.isFolder else { return }
        let old = place.path
        try MarkStore(database: database).move(from: old, to: FilePath(old.place, [url.lastPathComponent]))
    }

    private static func place(_ row: Row) -> OutsidePlace? {
        UUID(uuidString: row["id"]).map { OutsidePlace(id: $0, name: row["name"], isFolder: row["isFolder"]) }
    }
}
