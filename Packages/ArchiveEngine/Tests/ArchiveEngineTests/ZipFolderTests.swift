import ArchiveCore
@testable import ArchiveEngine
import Foundation
import Testing

/// Packs what is on the disk, the way the user does it.
struct ZipFolderTests {
    private let source: TemporaryFolder
    private let target: TemporaryFolder

    init() throws {
        source = try TemporaryFolder()
        target = try TemporaryFolder()
    }

    private var archive: URL { target.url.appendingPathComponent("test.zip") }

    private final class Fractions: @unchecked Sendable {
        // SAFETY: only used while holding the lock.
        private var values: [Double] = []
        private let lock = NSLock()

        func add(_ value: Double) { lock.withLock { values.append(value) } }
        var all: [Double] { lock.withLock { values } }
    }

    @Test(arguments: [nil, "password"] as [String?])
    func packsFoldersWithEverythingInside(password: String?) async throws {
        for name in Sample.names { try source.write(String(repeating: name, count: 9_000), to: "Daşoguz/\(name)") }
        let empty = source.url.appendingPathComponent("Daşoguz/boş", isDirectory: true)
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        try source.write("", to: "Daşoguz/nothing.txt")
        try source.write("x", to: "Daşoguz/.DS_Store")
        let single = try source.write("single", to: "note.txt")

        let fractions = Fractions()
        let writer = ZipWriter(url: archive, password: password)
        let folder = source.url.appendingPathComponent("Daşoguz")
        let list = try PackingList([folder, single])
        #expect(list.links.isEmpty)
        try await writer.add(list) { fractions.add($0) }
        try await writer.finish()
        #expect(fractions.all == fractions.all.sorted())
        #expect(fractions.all.last == 1)

        let reader = ZipReader(url: archive)
        let entries = try await reader.contents().entries
        let files = try await reader.extracted(entries, password: password)
        var expected = try source.content()
        expected.removeValue(forKey: "Daşoguz/.DS_Store")
        #expect(files == expected)
        #expect(files["Daşoguz/boş"] == .some(nil))
        #expect(entries.allSatisfy { $0.kind == .folder || ($0.protection != .none) == (password != nil) })
    }

    /// The exact time survives, whatever time zone the archive is opened in.
    @Test func keepsTheDates() async throws {
        let date = Date(timeIntervalSince1970: 1_700_000_001)
        let file = try source.write("x", to: "a/note.txt"), folder = source.url.appendingPathComponent("a")
        for item in [file, folder] {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: item.path)
        }
        let writer = ZipWriter(url: archive)
        try await writer.add(PackingList([folder])) { _ in }
        try await writer.finish()

        let reader = ZipReader(url: archive)
        let entries = try await reader.contents().entries
        #expect(entries.map(\.path) == ["a/", "a/note.txt"])
        #expect(entries.map(\.modified) == [date, date])
        let copy = try TemporaryFolder()
        try await reader.extract(entries, to: copy.url) { _ in }
        let path = copy.url.appendingPathComponent("a/note.txt").path
        #expect(try FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date == date)
    }

    @Test func numbersEqualNames() async throws {
        let first = try source.write("1", to: "a/note.txt"), second = try source.write("2", to: "b/note.txt")
        let third = try source.write("3", to: "c/NOTE.txt"), other = try source.write("4", to: "d/12:30\\.txt")
        let writer = ZipWriter(url: archive)
        try await writer.add(PackingList([first, second, third, other])) { _ in }
        try await writer.finish()
        let entries = try await ZipReader(url: archive).contents().entries
        // Windows cannot tell "note" from "NOTE".
        #expect(entries.map(\.path) == ["note.txt", "note 2.txt", "NOTE 3.txt", "12_30_.txt"])
    }

    /// iOS allows both names. On Windows the second file would overwrite the first.
    @Test func numbersEqualNamesInsideAFolder() throws {
        for name in ["1:2.txt", "1_2.txt"] { try source.write(name, to: "a/\(name)") }
        let list = try PackingList([source.url.appendingPathComponent("a")])
        #expect(list.items.map(\.path.string) == ["a", "a/1_2.txt", "a/1_2 2.txt"])
    }

    /// A link could point to anything, so it is left out, and the user is told.
    @Test func leavesOutLinks() async throws {
        let secret = try target.write("secret", to: "secret.txt")
        try source.write("x", to: "a/note.txt")
        let link = source.url.appendingPathComponent("a/link.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: secret)

        let writer = ZipWriter(url: archive)
        let list = try PackingList([source.url.appendingPathComponent("a")])
        #expect(list.links == ["a/link.txt"])
        try await writer.add(list) { _ in }
        try await writer.finish()
        #expect(try await ZipReader(url: archive).contents().entries.map(\.path) == ["a/", "a/note.txt"])
    }

    @Test func tellsWhichFileIsMissing() async throws {
        let file = try source.write("x", to: "보고서.txt")
        let list = try PackingList([file])
        try FileManager.default.removeItem(at: file)
        #expect(throws: ArchiveError.cannotRead("보고서.txt")) { try PackingList([file]) }

        let writer = ZipWriter(url: archive)
        await #expect(throws: ArchiveError.cannotRead("보고서.txt")) { try await writer.add(list) { _ in } }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
    }

    /// The size is written before the content, so a file must not grow in between.
    @Test func noticesAFileThatChanges() throws {
        let handle = try ZipWriteHandle(url: archive, password: nil, level: 6)
        #expect(throws: ArchiveError.cannotRead("a.txt")) {
            try handle.addFile(EntryPath("a.txt"), size: 1, modified: .now) { write in
                try Data("longer".utf8).withUnsafeBytes(write)
            }
        }
    }

    @Test func provesTheProtection() async throws {
        for (name, password) in [("open.zip", nil), ("closed.zip", "password")] as [(String, String?)] {
            let url = target.url.appendingPathComponent(name)
            let writer = ZipWriter(url: url, password: password)
            try await writer.add(Data("x".utf8), at: EntryPath("a.txt"))
            try await writer.finish()
            #expect(try ZipWriter.isProtected(url) == (password != nil))
        }
    }

    #if os(Linux)
    /// Beyond 4 GB the format changes. The file has no content on the disk, so this takes only seconds.
    @Test func packsMoreThanFourGigabytes() async throws {
        let size: Int64 = 4_300_000_000
        let file = try source.write("", to: "large.bin")
        #expect(truncate(file.path, off_t(size)) == 0)
        let writer = ZipWriter(url: archive, level: .fast)
        try await writer.add(PackingList([file])) { _ in }
        try await writer.add(Data("x".utf8), at: EntryPath("after.txt"))
        try await writer.finish()

        let entries = try await ZipReader(url: archive).contents().entries
        #expect(entries.map(\.size) == [size, 1])
        var received: Int64 = 0
        try ZipReadHandle(url: archive).read(entries[0], password: nil) { received += Int64($0.count) }
        #expect(received == size)
    }
    #endif

    /// The build job opens these files with 7-Zip, so the proof does not rest on our own reader.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SAMPLE_DIR"] != nil))
    func writesSamplesForOtherTools() async throws {
        let directory = try URL(fileURLWithPath: #require(ProcessInfo.processInfo.environment["SAMPLE_DIR"]))
        for name in Sample.names { try source.write(String(repeating: name, count: 9_000), to: name) }
        let folders = Sample.names.compactMap { $0.split(separator: "/").first }
            .map { source.url.appendingPathComponent(String($0)) }
        for (name, password) in [("aes256.zip", Sample.password), ("plain.zip", nil)] as [(String, String?)] {
            let url = directory.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: url)
            let writer = ZipWriter(url: url, password: password, level: .smallest)
            try await writer.add(PackingList(folders)) { _ in }
            try await writer.finish()
        }
    }
}

/// The way the app uses the engine.
struct ArchiverTests {
    @Test func packsAndOpensAgain() async throws {
        let folder = try TemporaryFolder()
        let file = try folder.write("Hello", to: "보고서.txt")
        let archive = folder.url.appendingPathComponent("wrong name.txt")
        let tools = Archiver()
        try await tools.pack(PackingList([file]), into: archive, level: .normal, password: "x") { _ in }

        let reader = try await tools.reader(for: archive)
        let entries = try await reader.contents(password: nil, encoding: nil).entries
        #expect(try await reader.extracted(entries, password: "x") == ["보고서.txt": Data("Hello".utf8)])
    }

    @Test func knowsTheTypeByTheContent() async throws {
        let folder = try TemporaryFolder()
        #expect(try ArchiveFormat(of: Sample.url("sevenzip-aes256.zip")) == .zip)
        #expect(try ArchiveFormat(of: Sample.url("rar5-password.rar")) == .rar)
        for text in ["", "PK", "Just text, but called an archive"] {
            let file = try folder.write(text, to: "a.zip")
            await #expect(throws: ArchiveError.notAnArchive) { try await Archiver().reader(for: file) }
        }
        let missing = folder.url.appendingPathComponent("missing.zip")
        #expect(throws: ArchiveError.cannotOpen) { try ArchiveFormat(of: missing) }
    }

    @Test func opensAnArchiveWithoutFiles() async throws {
        let folder = try TemporaryFolder()
        let archive = folder.url.appendingPathComponent("empty.zip")
        try RawZip.file([]).write(to: archive)
        let reader = try await Archiver().reader(for: archive)
        #expect(try await reader.contents(password: nil, encoding: nil).entries.isEmpty)
    }
}
