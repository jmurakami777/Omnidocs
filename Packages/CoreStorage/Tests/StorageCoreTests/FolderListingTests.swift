import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct FolderListingTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    @Test func describesFilesAndFolders() throws {
        try folder.file("보고서.pdf", "12345")
        try folder.folder("Türkmençe")
        let entries = try FolderListing.entries(in: folder.url)

        let file = try #require(entries.first { !$0.isFolder })
        #expect(file.name == "보고서.pdf")
        #expect(file.kind == .pdf)
        #expect(file.size == 5)
        #expect(file.isDownloaded)
        #expect(file.number != 0)
        #expect(abs(try #require(file.modified).timeIntervalSinceNow) < 60)
        #expect(entries.first(where: \.isFolder)?.name == "Türkmençe")
        #expect(entries.first(where: \.isFolder)?.kind == .folder)
    }

    @Test func leavesOutHiddenFilesAndLinks() throws {
        let file = try folder.file("a.txt")
        try folder.file(".hidden")
        try FileManager.default.createSymbolicLink(
            at: folder.url.appendingPathComponent("link.txt"), withDestinationURL: file
        )
        #expect(try FolderListing.entries(in: folder.url).map(\.name) == ["a.txt"])
    }

    @Test func showsFilesThatAreStillInTheCloud() throws {
        try folder.file(".Справка.docx.icloud")
        let entry = try #require(try FolderListing.entries(in: folder.url).first)
        #expect(entry.name == "Справка.docx")
        #expect(entry.kind == .word)
        #expect(!entry.isDownloaded)
        #expect(FolderListing.entry(at: folder.url.appendingPathComponent("Справка.docx")) == entry)
    }

    @Test func aFileKeepsItsNumberWhenItMoves() throws {
        let old = try folder.file("a.txt")
        let number = FolderListing.entry(at: old)?.number
        let new = folder.url.appendingPathComponent("b.txt")
        try FileManager.default.moveItem(at: old, to: new)
        #expect(FolderListing.entry(at: new)?.number == number)
        #expect(FolderListing.entry(at: old) == nil)
    }

    @Test func reportsAMissingFolder() {
        let missing = folder.url.appendingPathComponent("missing")
        #expect(throws: StorageError.notFound("missing")) { try FolderListing.entries(in: missing) }
    }

    @Test func scansAllLevels() throws {
        try folder.file("a.txt", "1")
        try folder.file("x/y/b.txt", "22")
        let scan = try FolderListing.scan(folder.url)
        #expect(Set(scan.files.keys.map(\.string)) == ["a.txt", "x", "x/y", "x/y/b.txt"])
        #expect(scan.isComplete)
        #expect(scan.totalSize == 3)
    }

    @Test func knowsWhetherACopyIsComplete() throws {
        for name in ["original", "same"] { try folder.file("\(name)/x/a.txt", "1") }
        try folder.file("shorter/x/a.txt")
        try folder.file("empty/x/b.txt", "1")
        try folder.file("cloud/x/.a.txt.icloud", "1")
        let original = folder.url.appendingPathComponent("original")

        func isComplete(_ name: String) throws -> Bool {
            try FolderListing.isComplete(folder.url.appendingPathComponent(name), of: original)
        }
        #expect(try isComplete("same"))
        for name in ["shorter", "empty", "cloud", "original/x/a.txt", "missing"] {
            #expect(try !isComplete(name), "\(name)")
        }
        #expect(try FolderListing.isComplete(folder.file("a.txt", "1"), of: folder.file("b.txt", "2")))
        #expect(try !FolderListing.isComplete(folder.file("a.txt", "12"), of: folder.file("b.txt", "2")))
    }

    @Test func noticesANewVersionOfTheSameLength() throws {
        let file = try folder.file("x/a.txt", "1")
        let x = folder.url.appendingPathComponent("x")
        let states = try [x, file].map(FolderListing.state)
        #expect(try [x, file].map(FolderListing.state) == states)

        try folder.file("x/a.txt", "2")
        try FileManager.default.setAttributes([.modificationDate: Date.now + 5], ofItemAtPath: file.path)
        #expect(try FolderListing.state(of: x) != states[0])
        #expect(try FolderListing.state(of: file) != states[1])

        let missing = folder.url.appendingPathComponent("missing")
        #expect(throws: StorageError.notFound("missing")) { try FolderListing.state(of: missing) }
    }

    @Test func aFolderItCannotReadMakesTheScanIncomplete() throws {
        try folder.file("a.txt")
        let locked = try folder.folder("locked")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }

        let scan = try FolderListing.scan(folder.url)
        #expect(!scan.isComplete)
        #expect(scan.files.count == 2)
    }

    @Test func aScanCanBeCancelled() async throws {
        let url = folder.url
        let scan = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try FolderListing.scan(url)
        }
        await #expect(throws: CancellationError.self) { try await scan.value }
    }
}
