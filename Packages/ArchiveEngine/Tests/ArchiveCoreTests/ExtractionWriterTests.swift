import ArchiveCore
import Foundation
import Testing

/// Every test gets its own folder, which disappears afterwards.
final class ExtractionWriterTests {
    private let folder: URL
    private let writer: ExtractionWriter

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        writer = ExtractionWriter(folder: folder)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func write(_ path: String, _ text: String = "x", announced: Int64? = nil, modified: Date? = nil) throws {
        let data = Data(text.utf8)
        try writer.writeFile(EntryPath(path), size: announced ?? Int64(data.count), modified: modified) { consume in
            // In two pieces, the way it really arrives.
            let half = data.count / 2
            try data.prefix(half).withUnsafeBytes(consume)
            try data.dropFirst(half).withUnsafeBytes(consume)
        }
    }

    private func files() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: folder.path).sorted()
    }

    private func text(_ path: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
    }

    @Test func writesFilesAndFolders() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try write("문서/Türkmençe/справка.txt", "Hello", modified: date)
        try writer.createFolder(EntryPath("문서/empty"))
        try write("문서/none.txt", "")

        let expected = ["문서", "문서/Türkmençe", "문서/Türkmençe/справка.txt", "문서/empty", "문서/none.txt"]
        #expect(try files() == expected.sorted())
        #expect(try text("문서/Türkmençe/справка.txt") == "Hello")
        let path = folder.appendingPathComponent("문서/Türkmençe/справка.txt").path
        let attributes = try FileManager.default.attributesOfItem(atPath: path)
        #expect(attributes[.modificationDate] as? Date == date)
    }

    @Test func neverOverwritesWithinAnArchive() throws {
        try write("a/note.txt", "first")
        try write("a/note.txt", "second")
        try write("a/note.txt", "third")
        try write(".hidden", "1")
        try write(".hidden", "2")
        #expect(try text("a/note.txt") == "first")
        #expect(try text("a/note 2.txt") == "second")
        #expect(try text("a/note 3.txt") == "third")
        #expect(try text(".hidden 2") == "2")
    }

    /// A folder with the name of a file must not swallow the file, and the other way round.
    @Test func separatesFilesFromFoldersWithTheSameName() throws {
        try write("a", "file")
        try write("a/b.txt", "inside")
        try write("a/c.txt", "inside too")
        #expect(try files() == ["a", "a 2", "a 2/b.txt", "a 2/c.txt"])
    }

    @Test func shortensNamesThatGetANumber() throws {
        let long = String(repeating: "가", count: 83) + ".txt" // 253 bytes
        try write(long, "1")
        try write(long, "2")
        // On the devices of Apple, a list of files shows every letter in its parts.
        let names = try files().map(\.precomposedStringWithCanonicalMapping)
        #expect(names.count == 2)
        #expect(names.allSatisfy { $0.utf8.count <= 255 && $0.hasSuffix(".txt") })
    }

    @Test(arguments: [2, 1_000])
    func refusesAFalseSize(announced: Int64) throws {
        #expect(throws: ArchiveError.damaged) { try write("a.txt", "Hello", announced: announced) }
        #expect(try files().isEmpty)
    }

    @Test func leavesNothingBehindAfterAFailure() throws {
        #expect(throws: CancellationError.self) {
            try writer.writeFile(EntryPath("a.txt"), size: 4, modified: nil) { consume in
                try Data("ab".utf8).withUnsafeBytes(consume)
                throw CancellationError()
            }
        }
        #expect(try files().isEmpty)
    }

    /// A link that somebody else put there is not followed.
    @Test func doesNotFollowLinks() throws {
        let outside = folder.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".txt")
        let link = folder.appendingPathComponent("a.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
        try write("a.txt", "Hello")
        #expect(!FileManager.default.fileExists(atPath: outside.path))
        #expect(try text("a 2.txt") == "Hello")
    }

    @Test func tellsWhyItCannotWrite() throws {
        try FileManager.default.removeItem(at: folder)
        #expect(throws: ArchiveError.cannotWrite) { try write("a.txt") }
    }
}
