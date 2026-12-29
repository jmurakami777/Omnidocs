import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct TrashStoreTests {
    private let folder: TemporaryFolder
    private let trash: TrashStore

    init() throws {
        folder = try TemporaryFolder()
        trash = TrashStore(folder: folder.url.appendingPathComponent("Trash"))
    }

    @Test func returnsAFolderWithEverythingInIt() throws {
        let origin = FilePath(.workspace, ["문서"])
        let marks = [origin.appending("çözgüt.txt"): FileMarks(isFavourite: true)]
        try folder.file("문서/çözgüt.txt", "12345")
        #expect(try trash.items().isEmpty)

        let item = try trash.discard(folder.url.appendingPathComponent("문서"), origin: origin, marks: marks)
        #expect(try folder.names() == ["Trash"])
        #expect(try trash.items() == [item])
        #expect(item.name == "문서")
        #expect(item.size == 5)
        #expect(item.isFolder)
        #expect(item.marks == marks)

        #expect(try trash.restore(item, into: folder.url).lastPathComponent == "문서")
        #expect(try folder.content("문서/çözgüt.txt") == "12345")
        #expect(try trash.items().isEmpty)
        #expect(throws: StorageError.notFound("문서")) { try trash.restore(item, into: folder.url) }
    }

    @Test func doesNotReplaceANewerFile() throws {
        let item = try trash.discard(folder.file("a.txt", "old"), origin: FilePath(.workspace, ["a.txt"]))
        try folder.file("a.txt", "new")
        #expect(try trash.restore(item, into: folder.url).lastPathComponent == "a 2.txt")
        #expect(try folder.content("a.txt") == "new")
        #expect(try folder.content("a 2.txt") == "old")
    }

    @Test func keepsFilesWithTheSameNameApart() throws {
        let path = FilePath(.workspace, ["a.txt"])
        let first = try trash.discard(folder.file("a.txt", "1"), origin: path, now: Date(timeIntervalSince1970: 1))
        let second = try trash.discard(folder.file("a.txt", "2"), origin: path, now: Date(timeIntervalSince1970: 2))
        #expect(try trash.items() == [second, first])

        try trash.delete(second)
        #expect(try trash.items() == [first])
        _ = try trash.restore(first, into: folder.url)
        #expect(try folder.content("a.txt") == "1")
    }

    @Test func onlyCopiesFilesFromOutside() throws {
        let file = try folder.file("a.txt", "1")
        let item = try trash.discard(file, origin: FilePath(.outside(UUID()), ["a.txt"]))
        #expect(try folder.content("a.txt") == "1")
        try FileOperations.remove(file)
        _ = try trash.restore(item, into: folder.url)
        #expect(try folder.content("a.txt") == "1")
        #expect(try trash.items().isEmpty)
    }

    @Test(arguments: [Place.workspace, .outside(UUID())])
    func aFailedRestoreLeavesTheFileInTheTrash(place: Place) throws {
        struct Failure: Error {}
        let item = try trash.discard(folder.file("x/a.txt", "1"), origin: FilePath(place, ["x", "a.txt"]))
        let target = try folder.folder("target")
        #expect(throws: Failure.self) { try trash.restore(item, into: target) { _ in throw Failure() } }
        #expect(try folder.names("target").isEmpty)
        #expect(try trash.items() == [item])

        _ = try trash.restore(item, into: target)
        #expect(try folder.content("target/a.txt") == "1")
    }

    @Test func offersTheFileEvenWithoutItsDescription() throws {
        let origin = FilePath(.workspace, ["x", "Справка.txt"])
        let item = try trash.discard(folder.file("Справка.txt", "1"), origin: origin)
        try folder.file("Trash/\(item.id.uuidString)/info.json", "damaged")
        try folder.file("Trash/not a deleted file")

        let found = try #require(try trash.items().first)
        #expect(found.id == item.id)
        #expect(found.name == "Справка.txt")
        #expect(found.origin == FilePath(.workspace, ["Справка.txt"]))
        #expect(try trash.restore(found, into: folder.url).lastPathComponent == "Справка.txt")
    }

    @Test func aMissingFileLeavesNoTrace() throws {
        let missing = folder.url.appendingPathComponent("missing.txt")
        #expect(throws: StorageError.notFound("missing.txt")) {
            try trash.discard(missing, origin: FilePath(.workspace, ["missing.txt"]))
        }
        #expect(try trash.items().isEmpty)
    }
}
