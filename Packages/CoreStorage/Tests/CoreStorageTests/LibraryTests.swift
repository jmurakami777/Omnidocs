import CoreStorage
import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct LibraryTests {
    private let folder: TemporaryFolder
    private let library: Library

    init() async throws {
        folder = try TemporaryFolder()
        library = try await Self.open(folder)
    }

    private static func open(_ folder: TemporaryFolder) async throws -> Library {
        try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support")
        )
    }

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    private func names(in folder: FilePath = FilePath()) async throws -> [String] {
        try await library.items(in: folder).map(\.name).sorted()
    }

    private func item(_ string: String) async throws -> FileItem {
        let parent = try #require(path(string).parent)
        return try #require(try await library.items(in: parent).first { $0.path == path(string) })
    }

    // MARK: New files

    @Test func showsNewFilesOnlyWhenTheyAreComplete() async throws {
        try folder.file("Documents/보고서/old.txt")
        let library = library
        let created = try await library.create(in: FilePath()) { work in
            #expect(try FileManager.default.contentsOfDirectory(atPath: work.path).isEmpty)
            let new = work.appendingPathComponent("보고서", isDirectory: true)
            try FileManager.default.createDirectory(at: new, withIntermediateDirectories: false)
            try Data("x".utf8).write(to: new.appendingPathComponent("new.txt"))
            try Data("x".utf8).write(to: work.appendingPathComponent("draft.txt"))
            #expect(try await library.items(in: FilePath()).map(\.name) == ["보고서"])
            return [new]
        }
        #expect(created == [path("보고서 2")])
        #expect(try await names() == ["보고서", "보고서 2"])
        #expect(try folder.names("Documents/보고서 2") == ["new.txt"])
    }

    @Test func leavesNothingBehindWhenCreatingFails() async throws {
        let library = library, folder = folder
        await #expect(throws: StorageError.noSpace) {
            try await library.create(in: FilePath()) { work in
                try Data("x".utf8).write(to: work.appendingPathComponent("half.txt"))
                throw StorageError.noSpace
            }
        }
        let task = Task {
            try await library.create(in: FilePath()) { work in
                let file = work.appendingPathComponent("complete.txt")
                try Data("x".utf8).write(to: file)
                withUnsafeCurrentTask { $0?.cancel() }
                return [file]
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try folder.names("Documents").isEmpty)
    }

    /// Several files come together or not at all.
    @Test func takesBackWhatIsNotComplete() async throws {
        try folder.file("Documents/a.txt", "old")
        await #expect(throws: StorageError.self) {
            try await library.create(in: FilePath()) { work in
                let file = work.appendingPathComponent("a.txt")
                try Data("new".utf8).write(to: file)
                return [file, work.appendingPathComponent("missing.txt")]
            }
        }
        #expect(try await names() == ["a.txt"])
        #expect(try folder.content("Documents/a.txt") == "old")
    }

    @Test func findsASingleItem() async throws {
        let outside = try await library.receive(folder.file("Mail/보고서.txt", "12345"))
        #expect(try await library.item(at: outside).size == 5)
        try folder.file("Documents/x/a.txt")
        #expect(try await library.item(at: path("x")).kind == .folder)
        let missing = path("x/b.txt")
        await #expect(throws: StorageError.notFound("b.txt")) { try await library.item(at: missing) }
    }

    @Test func knowsTheFreeSpace() async throws {
        #expect(try await #require(library.freeSpace(in: FilePath())) > 0)
        #expect(await library.freeSpace(in: FilePath(.outside(UUID()))) == nil)
    }

    // MARK: Tags and favourites

    @Test func marksFollowAFileThroughRenamedAndMovedFolders() async throws {
        try folder.file("Documents/Türkmençe/çözgüt.docx")
        let file = path("Türkmençe/çözgüt.docx")
        let tag = try await library.createTag(named: "Möhüm", color: .red)
        try await library.setTag(tag, on: [file], isOn: true)
        try await library.setFavourite(true, for: [file])

        let renamed = try await library.rename(path("Türkmençe"), to: "Справки")
        let archive = try await library.createFolder(named: "보관", in: FilePath())
        try await library.move([renamed], to: archive)

        let moved = path("보관/Справки/çözgüt.docx")
        let item = try await item(moved.string)
        #expect(item.isFavourite)
        #expect(item.tags == [tag])
        #expect(try await library.items(in: .favourites).map(\.path) == [moved])
        #expect(try await library.items(in: .tag(tag.id)).map(\.path) == [moved])
    }

    @Test func similarNamesAreNotMixedUp() async throws {
        let others = ["Annex 2/a.txt", "Annex0/a.txt", "O'Neil \"50%\"_.txt"]
        for name in ["Annex/a.txt"] + others { try folder.file("Documents/\(name)") }
        try await library.setFavourite(true, for: others.map(path))
        _ = try await library.rename(path("Annex"), to: "Annexes")
        try await library.moveToTrash([path("Annexes")])
        #expect(Set(try await library.items(in: .favourites).map(\.path)) == Set(others.map(path)))
        #expect(try await item("O'Neil \"50%\"_.txt").isFavourite)
    }

    @Test func marksCanBeTakenOffAgain() async throws {
        try folder.file("Documents/a.txt")
        let tag = try await library.createTag(named: "x", color: .blue)
        try await library.setTag(tag, on: [path("a.txt")], isOn: true)
        try await library.setFavourite(true, for: [path("a.txt")])
        try await library.setTag(tag, on: [path("a.txt")], isOn: false)
        try await library.setFavourite(false, for: [path("a.txt")])
        #expect(try await item("a.txt").tags.isEmpty)
        #expect(try await !item("a.txt").isFavourite)
        #expect(try await library.items(in: .tag(tag.id)).isEmpty)
    }

    @Test func tagsHaveUniqueNames() async throws {
        let first = try await library.createTag(named: " Annex 10 ", color: .red)
        let second = try await library.createTag(named: "Annex 2", color: .green)
        #expect(try await library.tags() == [second, first])
        await #expect(throws: StorageError.nameTaken("Annex 2")) {
            try await library.createTag(named: "Annex 2", color: .blue)
        }
        await #expect(throws: StorageError.nameTaken("Annex 2")) {
            try await library.update(Tag(id: first.id, name: "Annex 2", color: .red))
        }
        await #expect(throws: StorageError.invalidName) { try await library.createTag(named: " ", color: .blue) }

        let changed = Tag(id: first.id, name: "Möhüm", color: .purple)
        try await library.update(changed)
        try await library.delete(second)
        #expect(try await library.tags() == [changed])
    }

    @Test func remembersWhatWasOpenedLast() async throws {
        let count = 53
        for number in 1...count {
            try folder.file("Documents/\(number).txt")
            try await library.markOpened(path("\(number).txt"))
        }
        try await library.markOpened(path("10.txt"))
        let recents = try await library.items(in: .recents).map(\.name)
        #expect(recents.count == 50)
        #expect(recents.prefix(3) == ["10.txt", "53.txt", "52.txt"])
        await #expect(throws: StorageError.notFound("x.txt")) { try await library.markOpened(path("x.txt")) }
    }

    // MARK: Changes made by other apps

    @Test func findsFilesThatAnotherAppMoved() async throws {
        let first = try folder.file("Documents/a.txt")
        let second = try folder.file("Documents/b.txt")
        try await library.setFavourite(true, for: [path("a.txt"), path("b.txt")])

        try folder.folder("Documents/x")
        try FileManager.default.moveItem(at: first, to: folder.url.appendingPathComponent("Documents/x/c.txt"))
        try FileManager.default.removeItem(at: second)
        try await library.refresh()
        #expect(try await library.items(in: .favourites).map(\.path) == [path("x/c.txt")])

        try folder.file("Documents/b.txt")
        #expect(try await !item("b.txt").isFavourite)
    }

    @Test func twoFilesCanSwapTheirNames() async throws {
        let first = try folder.file("Documents/a.txt")
        let second = try folder.file("Documents/b.txt")
        let tag = try await library.createTag(named: "x", color: .teal)
        try await library.setFavourite(true, for: [path("a.txt")])
        try await library.setTag(tag, on: [path("b.txt")], isOn: true)

        let between = folder.url.appendingPathComponent("Documents/c.txt")
        try FileManager.default.moveItem(at: first, to: between)
        try FileManager.default.moveItem(at: second, to: first)
        try FileManager.default.moveItem(at: between, to: second)
        try await library.refresh()

        #expect(try await item("b.txt").isFavourite)
        #expect(try await item("a.txt").tags == [tag])
    }

    @Test(.timeLimit(.minutes(1))) func tellsEveryWindowAboutChanges() async throws {
        let updates = await library.updates(in: nil)
        _ = try await library.createFolder(named: "x", in: FilePath())
        var iterator = updates.makeAsyncIterator()
        let update: Void? = await iterator.next()
        #expect(update != nil)
    }

    #if canImport(Darwin)
    @Test(.timeLimit(.minutes(1))) func noticesFilesFromOtherApps() async throws {
        let updates = await library.updates(in: FilePath())
        try folder.file("Documents/new.txt")
        var iterator = updates.makeAsyncIterator()
        let update: Void? = await iterator.next()
        #expect(update != nil)
    }
    #endif

    // MARK: Files

    @Test func addsFilesFromOtherApps() async throws {
        let mail = try folder.file("Mail/보고서.txt", "1")
        let sent = try folder.file("Documents/Inbox/보고서.txt", "2")
        let added = try await library.add([mail, sent], to: FilePath())
        #expect(added.map(\.name) == ["보고서.txt", "보고서 2.txt"])
        #expect(try folder.content("Mail/보고서.txt") == "1")
        #expect(try folder.content("Documents/보고서 2.txt") == "2")
        // The empty drop folder of iOS is gone.
        #expect(try await names().count == 2)
    }

    @Test func knowsWhereAReceivedFileIs() async throws {
        let own = try await library.receive(try folder.file("Documents/x/a.zip"))
        #expect(own == path("x/a.zip"))

        let sent = try await library.receive(try folder.file("Documents/Inbox/b.zip"))
        #expect(sent == path("b.zip"))

        let outside = try await library.receive(try folder.file("Cloud/c.zip", "1"))
        #expect(outside.name == "c.zip")
        #expect(try String(contentsOf: await library.url(for: outside), encoding: .utf8) == "1")
    }

    @Test func duplicatesAndCopies() async throws {
        try folder.file("Documents/x/a.txt", "1")
        try await library.duplicate([path("x/a.txt")])
        try await library.copy([path("x")], to: FilePath())
        #expect(try await names() == ["x", "x 2"])
        #expect(try await names(in: path("x 2")) == ["a 2.txt", "a.txt"])
        #expect(try await library.url(for: path("x 2/a.txt")).lastPathComponent == "a.txt")
        await #expect(throws: StorageError.notFound("b.txt")) { try await library.url(for: path("b.txt")) }
    }

    @Test func aFolderCannotGoIntoItself() async throws {
        try folder.file("Documents/x/y/a.txt")
        await #expect(throws: StorageError.movesIntoItself("x")) {
            try await library.move([path("x")], to: path("x/y"))
        }
        await #expect(throws: StorageError.movesIntoItself("x")) {
            try await library.copy([path("x")], to: path("x"))
        }
        await #expect(throws: StorageError.invalidName) { try await library.rename(FilePath(), to: "x") }
    }

    @Test func goesOnAfterAFailure() async throws {
        try folder.file("Documents/b.txt")
        let target = try await library.createFolder(named: "x", in: FilePath())
        await #expect(throws: StorageError.notFound("a.txt")) {
            try await library.move([path("a.txt"), path("b.txt")], to: target)
        }
        #expect(try await names(in: target) == ["b.txt"])
        // Already there, so nothing happens.
        try await library.move([target.appending("b.txt")], to: target)
        #expect(try await names(in: target) == ["b.txt"])
    }

    // MARK: Trash

    @Test func theTrashKeepsTheTagsOfAWholeFolder() async throws {
        try folder.file("Documents/문서/a.txt", "1")
        let tag = try await library.createTag(named: "Möhüm", color: .red)
        try await library.setTag(tag, on: [path("문서/a.txt")], isOn: true)
        try await library.setFavourite(true, for: [path("문서")])

        try await library.moveToTrash([path("문서")])
        #expect(try await names().isEmpty)
        #expect(try await library.items(in: .favourites).isEmpty)

        try await library.delete(tag)
        try await library.restore(try await library.trash())
        #expect(try await item("문서").isFavourite)
        #expect(try await item("문서/a.txt").tags.map(\.name) == ["Möhüm"])
        #expect(try await library.tags().map(\.color) == [.red])
        #expect(try await library.trash().isEmpty)
    }

    @Test func createsTheOriginalFolderAgain() async throws {
        try folder.file("Documents/x/a.txt", "1")
        try await library.moveToTrash([path("x/a.txt")])
        try await library.moveToTrash([path("x")])
        let items = try await library.trash()
        #expect(items.map(\.name) == ["x", "a.txt"])

        try await library.deleteForever([items[0]])
        try await library.restore([items[1]])
        #expect(try folder.content("Documents/x/a.txt") == "1")
    }

    // MARK: Places outside the app

    @Test func remembersAFolderOutside() async throws {
        let outside = try folder.folder("Cloud/Şertnamalar")
        try folder.file("Cloud/Şertnamalar/a.txt", "1")
        let path = try await library.addPlace(outside)
        let place = try #require(try await library.places().first)
        #expect(place.path == path)
        #expect(place.name == "Şertnamalar")
        #expect(place.isFolder)
        #expect(try await library.addPlace(outside) == path)
        try await library.setFavourite(true, for: [place.path.appending("a.txt")])

        let reopened = try await Self.open(folder)
        #expect(try await reopened.places() == [place])
        let item = try #require(try await reopened.items(in: place.path).first)
        #expect(item.isFavourite)
        #expect(item.isDownloaded)
        #expect(try await reopened.url(for: item.path).lastPathComponent == "a.txt")

        try await reopened.removePlace(place.id)
        #expect(try await reopened.places().isEmpty)
        #expect(try await reopened.items(in: .favourites).isEmpty)
        await #expect(throws: StorageError.self) { try await reopened.items(in: place.path) }
        #expect(try folder.content("Cloud/Şertnamalar/a.txt") == "1")
    }

    @Test func aFolderOfTheAppIsNotAnotherPlace() async throws {
        #expect(try await library.addPlace(try folder.folder("Documents/문서")) == path("문서"))
        #expect(try await library.addPlace(folder.url.appendingPathComponent("Documents")) == FilePath())
        #expect(try await library.places().isEmpty)
    }

    @Test func remembersASingleFileOutside() async throws {
        let path = try await library.addPlace(try folder.file("Mail/보고서.zip", "1"))
        #expect(try await library.places().map(\.isFolder) == [false])
        #expect(path.name == "보고서.zip")
        try await library.markOpened(path)
        #expect(try await library.items(in: .recents).map(\.path) == [path])
        #expect(try String(contentsOf: await library.url(for: path), encoding: .utf8) == "1")
        try FileManager.default.removeItem(at: folder.url.appendingPathComponent("Mail/보고서.zip"))
        await #expect(throws: StorageError.notFound("보고서.zip")) { try await library.url(for: path) }
    }

    @Test func movesFilesBetweenPlacesWithTheirMarks() async throws {
        let outside = try await library.addPlace(try folder.folder("Cloud"))
        try folder.file("Documents/x/a.txt", "1")
        try await library.setFavourite(true, for: [path("x/a.txt")])

        try await library.move([path("x")], to: outside)
        #expect(try await names().isEmpty)
        #expect(try await library.items(in: .favourites).map(\.path) == [outside.appending("x").appending("a.txt")])

        try await library.moveToTrash([outside.appending("x")])
        #expect(try folder.names("Cloud").isEmpty)
        try await library.restore(try await library.trash())
        #expect(try folder.content("Cloud/x/a.txt") == "1")
        #expect(try await library.items(in: .favourites).count == 1)
    }

    // MARK: Database

    @Test func startsWithoutTagsWhenTheDatabaseIsDamaged() async throws {
        let other = try TemporaryFolder()
        try other.file("Documents/a.txt", "1")
        for _ in 1...2 {
            try other.file("Support/Database/library.sqlite", String(repeating: "damaged ", count: 1_000))
            for ending in ["-wal", "-shm"] {
                try? FileManager.default.removeItem(
                    at: other.url.appendingPathComponent("Support/Database/library.sqlite\(ending)")
                )
            }
            let library = try await Self.open(other)
            _ = try await library.createTag(named: "x", color: .red)
            #expect(try await library.items(in: FilePath()).map(\.name) == ["a.txt"])
            #expect(try other.names("Support") == ["Database", "Database damaged", "Search"])
        }
    }
}
