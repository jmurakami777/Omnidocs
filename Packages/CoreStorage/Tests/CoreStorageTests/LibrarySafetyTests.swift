import CoreStorage
import Foundation
import GRDB
import StorageCore
import StorageTestSupport
import Testing

/// Situations in which files or tags could get lost.
struct LibrarySafetyTests {
    private let folder: TemporaryFolder
    private let library: Library

    init() async throws {
        folder = try TemporaryFolder()
        library = try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support")
        )
    }

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    private func favourites() async throws -> [FilePath] {
        try await library.items(in: .favourites).map(\.path)
    }

    // MARK: Files

    /// The user can add a folder and also a folder inside it. Then one file has two paths.
    @Test func placesInsideEachOther() async throws {
        try folder.file("Cloud/sub/a.txt", "1")
        let outer = try await library.addPlace(folder.url.appendingPathComponent("Cloud")).path
        let inner = try await library.addPlace(folder.url.appendingPathComponent("Cloud/sub")).path

        await #expect(throws: StorageError.movesIntoItself("sub")) {
            try await library.move([outer.appending("sub")], to: inner)
        }
        await #expect(throws: StorageError.movesIntoItself("sub")) {
            try await library.copy([outer.appending("sub")], to: inner)
        }
        #expect(try folder.names("Cloud/sub") == ["a.txt"])

        // Already there, only by another path.
        try await library.move([outer.appending("sub").appending("a.txt")], to: inner)
        #expect(try folder.names("Cloud/sub") == ["a.txt"])
        #expect(try folder.content("Cloud/sub/a.txt") == "1")
    }

    @Test func neverRemovesAWholePlace() async throws {
        try folder.file("Cloud/a.txt", "1")
        try folder.file("Documents/b.txt", "2")
        let place = try await library.addPlace(folder.url.appendingPathComponent("Cloud")).path
        await #expect(throws: StorageError.self) { try await library.moveToTrash([place]) }
        await #expect(throws: StorageError.self) { try await library.move([place], to: FilePath()) }
        await #expect(throws: StorageError.self) { try await library.moveToTrash([FilePath()]) }
        await #expect(throws: StorageError.self) { try await library.move([FilePath()], to: place) }
        #expect(try folder.content("Cloud/a.txt") == "1")
        #expect(try folder.content("Documents/b.txt") == "2")
    }

    /// iCloud Drive can keep ".b.txt.icloud" in the place of a file that is not on the device.
    @Test func neverDeletesWhatIsStillInTheCloud() async throws {
        try folder.file("Cloud/x/a.txt", "1")
        try folder.file("Cloud/x/.b.txt.icloud", "stand-in")
        let place = try await library.addPlace(folder.url.appendingPathComponent("Cloud")).path

        await #expect(throws: StorageError.self) { try await library.move([place.appending("x")], to: FilePath()) }
        await #expect(throws: StorageError.self) { try await library.moveToTrash([place.appending("x")]) }
        #expect(try folder.names("Cloud/x") == [".b.txt.icloud", "a.txt"])
        #expect(try folder.names("Documents").isEmpty)
        #expect(try await library.trash().isEmpty)
    }

    @Test func aSingleFileFromOutsideReturnsToTheWorkspace() async throws {
        let file = try await library.addPlace(try folder.file("Mail/a.txt", "1")).path
        try await library.setFavourite(true, for: [file])
        try await library.moveToTrash([file])
        #expect(try folder.names("Mail").isEmpty)
        #expect(try await library.places().isEmpty)

        try await library.restore(try await library.trash())
        #expect(try folder.content("Documents/a.txt") == "1")
        #expect(try await favourites() == [path("a.txt")])
    }

    @Test func aStoppedCopyLeavesNothingBehind() async throws {
        try folder.file("Documents/x/a.txt")
        let target = try await library.createFolder(named: "y", in: FilePath())
        let copy = Task { try await library.copy([path("x")], to: target) }
        copy.cancel()
        await #expect(throws: CancellationError.self) { try await copy.value }
        #expect(try folder.names("Documents/y").isEmpty)
    }

    // MARK: Tags and favourites

    /// iOS gives access to this one file, not to its folder, so there is no way to rename it.
    @Test func aSingleFileFromOutsideKeepsItsName() async throws {
        let file = try await library.addPlace(try folder.file("Mail/a.txt", "1")).path
        await #expect(throws: StorageError.noAccess("a.txt")) { try await library.rename(file, to: "b.txt") }
        #expect(try folder.names("Mail") == ["a.txt"])
    }

    @Test func tagsStayWithAFileThatCannotBeRemoved() async throws {
        try folder.file("Cloud/x/a.txt", "1")
        let place = try await library.addPlace(folder.url.appendingPathComponent("Cloud")).path
        let file = place.appending("x").appending("a.txt")
        try await library.setFavourite(true, for: [file])

        let readOnly = folder.url.appendingPathComponent("Cloud/x").path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnly)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnly) }

        await #expect(throws: StorageError.noAccess("a.txt")) { try await library.move([file], to: FilePath()) }
        #expect(try folder.content("Cloud/x/a.txt") == "1")
        #expect(try folder.content("Documents/a.txt") == "1")
        #expect(try await favourites() == [file])
    }

    @Test func aNewFileStartsWithoutTheTagsOfAnOldOne() async throws {
        let names = ["a.txt", "b.txt", "x", "c.txt"]
        try folder.folder("Documents/x")
        for name in ["a.txt", "b.txt", "c.txt"] { try folder.file("Documents/\(name)") }
        try await library.moveToTrash([path("c.txt")])
        try folder.file("Documents/c.txt")
        try await library.setFavourite(true, for: names.map(path))
        for name in names {
            try FileManager.default.removeItem(at: folder.url.appendingPathComponent("Documents/\(name)"))
        }

        _ = try await library.add([try folder.file("Mail/a.txt")], to: FilePath())
        _ = try await library.add([try folder.file("Documents/Inbox/b.txt")], to: FilePath())
        _ = try await library.createFolder(named: "x", in: FilePath())
        try await library.restore(try await library.trash())
        #expect(try await library.items(in: FilePath()).count == names.count)
        #expect(try await favourites().isEmpty)
    }

    @Test func aFailedRestoreKeepsTheTags() async throws {
        try folder.file("Documents/a.txt", "1")
        try await library.setFavourite(true, for: [path("a.txt")])
        try await library.moveToTrash([path("a.txt")])

        let database = try DatabaseQueue(
            path: folder.url.appendingPathComponent("Support/Database/library.sqlite").path
        )
        try await database.write { database in
            try database.execute(sql: """
                CREATE TRIGGER full BEFORE INSERT ON file BEGIN SELECT RAISE(ABORT, 'disk full'); END
                """)
        }
        await #expect(throws: StorageError.tagsUnavailable) {
            try await library.restore(try await library.trash())
        }
        #expect(try folder.names("Documents").isEmpty)
        #expect(try await library.trash().map(\.name) == ["a.txt"])

        try await database.write { try $0.execute(sql: "DROP TRIGGER full") }
        try await library.restore(try await library.trash())
        #expect(try folder.content("Documents/a.txt") == "1")
        #expect(try await favourites() == [path("a.txt")])
    }
}
