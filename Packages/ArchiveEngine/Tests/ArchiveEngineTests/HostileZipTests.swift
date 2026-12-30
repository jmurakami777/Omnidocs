import ArchiveCore
import ArchiveEngine
import Foundation
import Testing

/// Archives from old tools, and archives that somebody made to do harm.
struct HostileZipTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private func reader(_ entries: [RawZip]) throws -> ZipReader {
        let url = folder.url.appendingPathComponent("test.zip")
        try RawZip.file(entries).write(to: url)
        return ZipReader(url: url)
    }

    @Test(arguments: ["../evil.txt", "a/../../evil.txt", "/evil.txt", "C:\\evil.txt", "..\\evil.txt"])
    func writesNothingOutsideTheFolder(name: String) async throws {
        let reader = try reader([RawZip(name), RawZip("good.txt")])
        let entries = try await reader.contents().entries
        #expect(try ArchiveTree(entries).allEntries.map(\.path) == ["good.txt"])

        // Even if somebody forgets the tree, the engine refuses.
        let target = folder.url.appendingPathComponent("a/b", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let before = try folder.content().keys.sorted()
        await #expect(throws: ArchiveError.self) { try await reader.extract(entries, to: target) { _ in } }
        #expect(try folder.content().keys.sorted() == before)
    }

    @Test func neverCreatesLinks() async throws {
        let link = RawZip("link").with {
            $0.mode = 0o120777
            $0.content = Data("/etc/passwd".utf8)
        }
        let reader = try reader([link, RawZip("link/evil.txt")])
        let entries = try await reader.contents().entries
        #expect(entries.first?.kind == .link)
        await #expect(throws: ArchiveError.unsafePath("link")) { try await reader.extracted(entries) }
        #expect(try await reader.extracted(ArchiveTree(entries).allEntries).keys.sorted() == ["link", "link/evil.txt"])
    }

    @Test func keepsFilesWithTheSameName() async throws {
        let second = RawZip("a.txt").with { $0.content = Data("2".utf8) }
        let reader = try reader([RawZip("a.txt"), second])
        let files = try await reader.extracted(reader.contents().entries)
        #expect(files == ["a.txt": Data("x".utf8), "a 2.txt": Data("2".utf8)])
    }

    /// The bytes were made with Python.
    @Test func readsNamesFromOldKoreanTools() async throws {
        let name: [UInt8] = [0xBA, 0xB8, 0xB0, 0xED, 0xBC, 0xAD, 0x2E, 0x74, 0x78, 0x74]
        let reader = try reader([RawZip(bytes: name)])
        let contents = try await reader.contents()
        #expect(contents.nameEncoding == .korean)
        #expect(contents.entries.map(\.path) == ["보고서.txt"])
        #expect(try await reader.extracted(contents.entries).keys.sorted() == ["보고서.txt"])

        // The user can choose another one.
        let other = try await reader.contents(encoding: .russianWindows)
        #expect(other.nameEncoding == .russianWindows)
        #expect(other.entries.map(\.path) == ["є\u{451}°нј\u{AD}.txt"])
    }

    /// Without the check, a file could become much larger than the warning said.
    @Test func stopsWhenMoreArrivesThanAnnounced() async throws {
        let liar = RawZip("a.txt").with {
            $0.content = Data(repeating: 0x61, count: 500_000)
            $0.declaredSize = 10
        }
        let reader = try reader([liar])
        let entries = try await reader.contents().entries
        await #expect(throws: ArchiveError.damaged) { try await reader.extracted(entries) }
    }

    /// Whatever is changed in the file, it must end in an error or a result, never in a crash.
    @Test func survivesDamagedFiles() async throws {
        let entries = [RawZip("a/보고서.txt").with { $0.flags = 1 << 11 }, RawZip("b.txt"), RawZip("c/")]
        let original = RawZip.file(entries)
        let url = folder.url.appendingPathComponent("test.zip")
        for index in original.indices {
            for value in [0x00, 0xFF, original[index] ^ 0x01] where value != original[index] {
                var bytes = original
                bytes[index] = value
                try bytes.write(to: url)
                let reader = ZipReader(url: url)
                guard let contents = try? await reader.contents(), contents.entries.count < 1_000 else { continue }
                let tree = try ArchiveTree(contents.entries)
                _ = try? await reader.extracted(tree.allEntries)
            }
        }
        for length in stride(from: 0, to: original.count, by: 7) {
            try original.prefix(length).write(to: url)
            _ = try? await ZipReader(url: url).contents()
        }
    }
}
