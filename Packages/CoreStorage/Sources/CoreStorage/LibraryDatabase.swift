import Foundation
import GRDB

/// Holds only what the file system cannot store. If it is lost, no file is lost with it.
enum LibraryDatabase {
    private static let folderName = "Database"
    private static let damagedFolderName = "Database damaged"
    private static let fileName = "library.sqlite"

    static func open(in support: URL) throws -> DatabasePool {
        do {
            return try migrated(in: support)
        } catch let error as DatabaseError where error.isDamage {
            // Kept for a later rescue. The whole folder moves, because the log files next to the database belong to it.
            let folder = support.appendingPathComponent(folderName)
            let damaged = support.appendingPathComponent(damagedFolderName)
            if FileManager.default.fileExists(atPath: damaged.path) {
                try FileManager.default.removeItem(at: damaged)
            }
            try FileManager.default.moveItem(at: folder, to: damaged)
            return try migrated(in: support)
        }
    }

    private static func migrated(in support: URL) throws -> DatabasePool {
        let folder = support.appendingPathComponent(folderName, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let database = try DatabasePool(path: folder.appendingPathComponent(fileName).path)
        try migrator.migrate(database)
        return database
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // Never change a migration that has shipped. Add a new one.
        migrator.registerMigration("tags, favourites and places") { database in
            try database.execute(sql: """
                CREATE TABLE file (
                    id INTEGER PRIMARY KEY,
                    place TEXT NOT NULL,
                    path TEXT NOT NULL,
                    number INTEGER NOT NULL,
                    created DOUBLE,
                    isFavourite BOOLEAN NOT NULL DEFAULT FALSE,
                    opened DOUBLE,
                    UNIQUE (place, path)
                );
                CREATE TABLE tag (
                    id INTEGER PRIMARY KEY,
                    name TEXT NOT NULL UNIQUE,
                    color TEXT NOT NULL
                );
                CREATE TABLE fileTag (
                    fileId INTEGER NOT NULL REFERENCES file (id) ON DELETE CASCADE,
                    tagId INTEGER NOT NULL REFERENCES tag (id) ON DELETE CASCADE,
                    PRIMARY KEY (fileId, tagId)
                ) WITHOUT ROWID;
                CREATE INDEX fileTagByTag ON fileTag (tagId);
                CREATE TABLE place (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    isFolder BOOLEAN NOT NULL,
                    bookmark BLOB NOT NULL
                );
                """)
        }
        migrator.registerMigration("what screens remember") { database in
            try database.execute(sql: "ALTER TABLE file ADD COLUMN memory BLOB")
        }
        return migrator
    }
}

extension DatabaseError {
    var isDamage: Bool { resultCode == .SQLITE_CORRUPT || resultCode == .SQLITE_NOTADB }
}
