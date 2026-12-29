import Foundation
import GRDB
import StorageCore
import TextCore

/// What the search knows about the names and texts of files. All of it can be built again from the files.
struct SearchIndex: Sendable {
    struct Match {
        let id: Int64
        let path: FilePath
        /// Whether the name is enough, without the text.
        let isNamed: Bool
    }

    private static let folderName = "Search"
    /// Around a match, in characters. Folding can shift the place a little.
    private static let window = 500

    /// Nil when there can be no index at all. Then only the search fails, everything else works.
    private let database: (any DatabaseWriter)?

    init(in support: URL) {
        let folder = support.appendingPathComponent(Self.folderName, isDirectory: true)
        database = (try? Self.open(folder)) ?? (try? Self.openEmpty(folder)) ?? (try? Self.openInMemory())
    }

    /// Instead of a damaged index.
    private static func openEmpty(_ folder: URL) throws -> any DatabaseWriter {
        try FileManager.default.removeItem(at: folder)
        return try open(folder)
    }

    /// For example when the storage is full.
    private static func openInMemory() throws -> any DatabaseWriter {
        let database = try DatabaseQueue()
        try migrator.migrate(database)
        return database
    }

    private static func open(_ folder: URL) throws -> any DatabaseWriter {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #if canImport(Darwin)
        // Nobody needs this in a backup.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var excluded = folder
        try excluded.setResourceValues(values)
        #endif
        var configuration = Configuration()
        // The index repeats what is in the files. When one is deleted, its text has to go as well.
        configuration.prepareDatabase { try $0.execute(sql: "PRAGMA secure_delete = ON") }
        let database = try DatabasePool(
            path: folder.appendingPathComponent("index.sqlite").path, configuration: configuration
        )
        try migrator.migrate(database)
        return database
    }

    private static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        // Never change a migration that has shipped. Add a new one.
        migrator.registerMigration("names and texts") { database in
            // The words are stored in groups of three letters, without their places. That keeps the index small,
            // and the search looks into the texts themselves anyway.
            try database.execute(sql: """
                CREATE TABLE file (
                    id INTEGER PRIMARY KEY AUTOINCREMENT,
                    place TEXT NOT NULL,
                    path TEXT NOT NULL,
                    version TEXT NOT NULL,
                    modified DOUBLE,
                    isWaiting BOOLEAN NOT NULL,
                    isPartial BOOLEAN NOT NULL DEFAULT FALSE,
                    size INTEGER NOT NULL DEFAULT 0,
                    UNIQUE (place, path)
                );
                CREATE INDEX waitingFile ON file (place, path) WHERE isWaiting;
                CREATE VIRTUAL TABLE words USING fts5(
                    name, text, original UNINDEXED, tokenize = 'trigram case_sensitive 1', detail = none
                );
                INSERT INTO words (words, rank) VALUES ('secure-delete', 1);
                """)
        }
        return migrator
    }

    // MARK: Files

    /// Takes over what is new or different in a folder and on every level below.
    /// - Parameter reader: the version of what can read the text of a file. Nil when there is no text to wait for.
    func compare(_ folder: FilePath, with scan: Scan, reader: (FolderEntry) -> Int?) throws {
        try writeAndClean { database in
            let tree = Subtree(inside: folder)
            let rows = try Row.fetchAll(
                database, sql: "SELECT id, path, version FROM file WHERE \(tree.condition)", arguments: tree.arguments
            )
            var known: [String: (id: Int64, version: String)] = [:]
            for row in rows { known[row["path"]] = (row["id"], row["version"]) }

            for (path, entry) in scan.files {
                let old = known.removeValue(forKey: path.key)
                let reader = reader(entry), version = "\(entry.version) \(reader ?? 0)"
                if old?.version == version { continue }
                if let old { try Self.remove(old.id, in: database) }
                try database.execute(
                    sql: "INSERT INTO file (place, path, version, modified, isWaiting) VALUES (?, ?, ?, ?, ?)",
                    arguments: [
                        path.place.description, path.key, version, entry.modified?.timeIntervalSince1970,
                        reader != nil,
                    ]
                )
                try database.execute(
                    sql: "INSERT INTO words (rowid, name, text, original) VALUES (?, ?, '', '')",
                    arguments: [database.lastInsertedRowID, SearchText.folded(path.name)]
                )
            }
            // Also when a folder could not be read. Reading a text once more is better than keeping one that is gone.
            for old in known.values { try Self.remove(old.id, in: database) }
        }
    }

    /// Forgets a file, or a folder with everything in it.
    func remove(_ path: FilePath) throws {
        try writeAndClean { database in
            let tree = Subtree(path)
            for sql in [
                "DELETE FROM words WHERE rowid IN (SELECT id FROM file WHERE \(tree.condition))",
                "DELETE FROM file WHERE \(tree.condition)",
            ] { try database.execute(sql: sql, arguments: tree.arguments) }
        }
    }

    /// Forgets the folders outside the app that the user has removed.
    func keepOnly(_ places: Set<Place>) throws {
        let known = try read { try String.fetchAll($0, sql: "SELECT DISTINCT place FROM file").compactMap(Place.init) }
        for place in known where !places.contains(place) { try remove(FilePath(place)) }
    }

    /// Files whose text is still to be read.
    func waiting(in folder: FilePath?, limit: Int) throws -> [(id: Int64, path: FilePath)] {
        let tree = folder.map(Subtree.init(inside:))
        return try read { database in
            try Row.fetchAll(
                database,
                sql: "SELECT id, place, path FROM file WHERE isWaiting AND \(tree?.condition ?? "TRUE") LIMIT ?",
                arguments: (tree?.arguments ?? []) + [limit]
            ).compactMap { row in Self.path(row).map { (row["id"], $0) } }
        }
    }

    /// The text could not be read now. The next search tries again.
    func postpone(_ id: Int64) throws {
        try write { database in
            try database.execute(sql: "UPDATE file SET isWaiting = FALSE, version = '' WHERE id = ?", arguments: [id])
        }
    }

    /// Nil when there is no text.
    func store(_ text: FileText?, for id: Int64) throws {
        let original = text?.content.precomposedStringWithCanonicalMapping ?? ""
        let folded = SearchText.folded(original)
        try write { database in
            try database.execute(
                sql: "UPDATE file SET isWaiting = FALSE, isPartial = ?, size = ? WHERE id = ?",
                arguments: [text?.isComplete == false, original.utf8.count, id]
            )
            try database.execute(
                sql: "UPDATE words SET text = ?, original = ? WHERE rowid = ?", arguments: [folded, original, id]
            )
        }
    }

    /// How much text the index holds, in bytes.
    func textSize() throws -> Int {
        try read { try Int.fetchOne($0, sql: "SELECT sum(size) FROM file") ?? 0 }
    }

    private static func remove(_ id: Int64, in database: Database) throws {
        try database.execute(sql: "DELETE FROM words WHERE rowid = ?", arguments: [id])
        try database.execute(sql: "DELETE FROM file WHERE id = ?", arguments: [id])
    }

    // MARK: Search

    /// First the files where the name is enough, then the newest.
    func matches(_ query: SearchQuery, in folder: FilePath?, limit: Int) throws -> [Match] {
        let words = query.words
        guard !words.isEmpty else { return [] }
        var conditions = words.map { _ in "(instr(name, ?) > 0 OR instr(text, ?) > 0)" }
        var arguments = StatementArguments(words + words.flatMap { [$0, $0] })
        if let groups = Self.groups(of: words) {
            conditions.append("words MATCH ?")
            arguments += [groups]
        }
        if let folder {
            let tree = Subtree(inside: folder)
            conditions.append(tree.condition)
            arguments += tree.arguments
        }
        // All SQL fragments are constants of this package. What the user typed only ever goes into `arguments`.
        let isNamed = words.map { _ in "instr(name, ?) > 0" }.joined(separator: " AND ")
        let sql = """
            SELECT file.id, place, path, \(isNamed) AS isNamed
            FROM words JOIN file ON file.id = words.rowid
            WHERE \(conditions.joined(separator: " AND "))
            ORDER BY isNamed DESC, modified DESC, path LIMIT ?
            """
        return try read { database in
            try Row.fetchAll(database, sql: sql, arguments: arguments + [limit]).compactMap { row in
                Self.path(row).map { Match(id: row["id"], path: $0, isNamed: row["isNamed"]) }
            }
        }
    }

    /// Around the first word that is not in the name. Nil when all are.
    func excerpt(of match: Match, _ query: SearchQuery) throws -> Excerpt? {
        let name = SearchText.folded(match.path.name)
        guard !match.isNamed, let word = query.words.first(where: { !name.contains($0) }) else { return nil }
        let text = try read { database in
            try String.fetchOne(
                database, sql: "SELECT substr(original, max(1, instr(text, ?) - ?), 2 * ?) FROM words WHERE rowid = ?",
                arguments: [word, Self.window, Self.window, match.id]
            )
        }
        return text.flatMap { Excerpt(of: $0, words: query.words) }
    }

    /// How many files in the folder were too large to be read to the end, and how many were not read at all.
    func gaps(in folder: FilePath?) throws -> (partlyRead: Int, unread: Int) {
        let tree = folder.map(Subtree.init(inside:))
        return try read { database in
            func count(_ column: String) throws -> Int { // Never anything from outside.
                try Int.fetchOne(
                    database, sql: "SELECT count(*) FROM file WHERE (\(column)) AND \(tree?.condition ?? "TRUE")",
                    arguments: tree?.arguments ?? []
                ) ?? 0
            }
            return try (count("isPartial"), count("isWaiting OR version = ''"))
        }
    }

    /// The groups of three letters that a file must have, so that not every text has to be looked at.
    /// Nil when all words are shorter, as many Korean ones are.
    private static func groups(of words: [String]) -> String? {
        let groups = words.flatMap { word in
            let letters = Array(word.unicodeScalars.prefix(40))
            return letters.indices.dropLast(2).map { start in
                String(String.UnicodeScalarView(letters[start..<start + 3]))
            }
        }
        if groups.isEmpty { return nil }
        return Set(groups).map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: " AND ")
    }

    private static func path(_ row: Row) -> FilePath? {
        Place(row["place"] as String).map { FilePath($0, string: row["path"]) }
    }

    // MARK: Database

    private func read<Value>(_ work: (Database) throws -> Value) throws -> Value {
        try with { try $0.read(work) }
    }

    private func write(_ work: (Database) throws -> Void) throws {
        try with { try $0.write(work) }
    }

    /// For work that can remove texts. They stay in the log of the database until that is emptied.
    private func writeAndClean(_ work: (Database) throws -> Void) throws {
        try with { database in
            let hasChanges = try database.write { database in
                let before = database.totalChangesCount
                try work(database)
                return database.totalChangesCount > before
            }
            // Not possible while another search is reading. Then the next one does it.
            if hasChanges { try? database.writeWithoutTransaction { _ = try $0.checkpoint(.truncate) } }
        }
    }

    private func with<Value>(_ work: (any DatabaseWriter) throws -> Value) throws -> Value {
        guard let database else { throw StorageError.searchUnavailable }
        do {
            return try work(database)
        } catch let error as DatabaseError {
            // Damage shows only when a part is read. The next search then starts from the files again.
            if error.isDamage, (try? database.erase()) != nil { try? Self.migrator.migrate(database) }
            throw StorageError.searchUnavailable
        }
    }
}

private extension FolderEntry {
    /// Different as soon as the file is another one, has other content or has arrived from the cloud.
    var version: String {
        "\(number) \(size) \(modified?.timeIntervalSince1970 ?? 0) \(isDownloaded)"
    }
}
