import ArchiveCore
import ArchiveEngine
import Foundation
import Testing

/// Archives that somebody made to do harm, or that were damaged on the way.
struct HostileRarTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private func reader(_ archive: Data, memory: UInt64 = 64 << 20) throws -> RarReader {
        let url = folder.url.appendingPathComponent("test.rar")
        try archive.write(to: url)
        return RarReader(url: url, memory: memory)
    }

    @Test(arguments: ["../evil.txt", "a/../../evil.txt", "/evil.txt", "C:\\evil.txt", "..\\evil.txt"])
    func writesNothingOutsideTheFolder(name: String) async throws {
        let raw = [RawRar(name), RawRar("good.txt")]
        for archive in [RawRar.file(raw), RawRar.oldFile(raw)] {
            let reader = try reader(archive)
            let entries = try await reader.contents().entries
            #expect(try ArchiveTree(entries).allEntries.map(\.path) == ["good.txt"])

            // Even if somebody forgets the tree, the engine refuses.
            let target = folder.url.appendingPathComponent("a/b", isDirectory: true)
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            let before = try folder.content().keys.sorted()
            await #expect(throws: ArchiveError.self) { try await reader.extract(entries, to: target) { _ in } }
            #expect(try folder.content().keys.sorted() == before)
        }
    }

    @Test(arguments: [RawRar.Redirection.unixLink, .windowsLink, .junction])
    func neverCreatesLinks(type: RawRar.Redirection) async throws {
        let link = RawRar("link").with {
            $0.redirection = type
            $0.target = "/etc/passwd"
        }
        try await expectNoLink(RawRar.file([link, RawRar("link/evil.txt")]))
    }

    @Test func neverCreatesLinksFromOldArchives() async throws {
        let link = RawRar("link").with {
            $0.mode = 0o120777
            $0.content = Data("/etc/passwd".utf8)
        }
        try await expectNoLink(RawRar.oldFile([link, RawRar("link/evil.txt")]))
    }

    private func expectNoLink(_ archive: Data) async throws {
        let reader = try reader(archive)
        let entries = try await reader.contents().entries
        #expect(entries.map(\.kind) == [.link, .file])
        await #expect(throws: ArchiveError.unsafePath("link")) { try await reader.extracted(entries) }
        #expect(try await reader.extracted(ArchiveTree(entries).allEntries).keys.sorted() == ["link", "link/evil.txt"])
    }

    @Test func keepsFilesWithTheSameName() async throws {
        let second = RawRar("a.txt").with { $0.content = Data("2".utf8) }
        let reader = try reader(RawRar.file([RawRar("a.txt"), second]))
        let files = try await reader.extracted(reader.contents().entries)
        #expect(files == ["a.txt": Data("x".utf8), "a 2.txt": Data("2".utf8)])
    }

    // MARK: Too large

    /// Without the size nobody could be warned.
    @Test func refusesAFileOfUnknownSize() async throws {
        let endless = RawRar("a.txt").with { $0.hasUnknownSize = true }
        let reader = try reader(RawRar.file([endless, RawRar("b.txt")]))
        let entries = try await reader.contents().entries
        #expect(entries.map(\.size) == [0, 1])
        await #expect(throws: ArchiveError.unsupported) { try await reader.data(entries[0]) }
        #expect(try await reader.data(entries[1]) == Data("x".utf8))
    }

    @Test(arguments: [0, 2, 1_000_000, 1 << 62, .max] as [UInt64])
    func refusesAFalseSize(size: UInt64) async throws {
        let liar = RawRar("a.txt").with { $0.declaredSize = size }
        let reader = try reader(RawRar.file([liar])), target = try TemporaryFolder()
        await #expect(throws: ArchiveError.self) {
            try await reader.extract(reader.contents().entries, to: target.url) { _ in }
        }
        #expect(try target.content().isEmpty)
    }

    @Test func takesNoMoreMemoryThanAllowed() async throws {
        // These say that they are packed and need 4 megabytes or, as only the newest archives can, 64 gigabytes.
        let small = RawRar("a.txt").with { $0.compression = 1 << 7 | 5 << 10 }
        let large = RawRar("a.txt").with { $0.compression = 1 << 7 | 19 << 10 | 1 }
        let cases: [(file: RawRar, memory: UInt64, error: ArchiveError)] = [
            (small, 2 << 20, .tooMuchMemory), (small, 8 << 20, .damaged),
            (large, 2 << 20, .tooMuchMemory), (large, .max, .tooMuchMemory),
        ]
        for (file, memory, error) in cases {
            let reader = try reader(RawRar.file([file]), memory: memory)
            let entry = try #require(try await reader.contents().entries.first)
            await #expect(throws: error) { try await reader.data(entry) }
        }
    }

    // MARK: Damaged

    private static let entries = [
        RawRar("a/보고서.txt").with { $0.content = Data("Hello".utf8) },
        RawRar("copy.txt").with {
            $0.redirection = .copy
            $0.target = "a/보고서.txt"
        },
        RawRar("c").with { $0.isFolder = true },
        RawRar("d.txt").with { $0.modified = 1_798_588_800 },
    ]

    @Test func noticesDamagedContent() async throws {
        let wrong = RawRar("a.txt").with { $0.checksum = 0 }
        for archive in [RawRar.file([wrong]), RawRar.oldFile([wrong])] {
            let reader = try reader(archive)
            let entry = try #require(try await reader.contents().entries.first)
            await #expect(throws: ArchiveError.damaged) { try await reader.data(entry) }
        }
    }

    /// Whatever is changed in the file, it must end in an error or a result, never in a crash.
    @Test func survivesDamagedFiles() async throws {
        for original in [RawRar.file(Self.entries), RawRar.oldFile(Self.entries.filter { $0.redirection == nil })] {
            for index in original.indices {
                for value in [0x00, 0xFF, original[index] ^ 0x01] where value != original[index] {
                    var bytes = original
                    bytes[index] = value
                    try await open(bytes)
                }
            }
            for length in 0..<original.count { try await open(original.prefix(length)) }
        }
    }

    /// The checksums are right here, so UnRAR believes the header.
    @Test func survivesFalseHeaders() async throws {
        let archives = [RawRar.blocks(Self.entries), RawRar.oldBlocks(Self.entries.filter { $0.redirection == nil })]
        for original in archives {
            for block in original.indices {
                let header = original[block].header
                for index in header.indices {
                    for value in [0x00, 0x7F, 0x80, 0xFF, header[index] ^ 0x01] where value != header[index] {
                        var blocks = original
                        blocks[block].header[index] = value
                        try await open(RawRar.file(blocks))
                    }
                }
            }
        }
    }

    private func open(_ archive: Data) async throws {
        let reader = try reader(archive)
        guard let contents = try? await reader.contents() else { return }
        for entry in contents.entries.prefix(10) {
            guard let files = try? await reader.extracted([entry]) else { continue }
            #expect(files.values.allSatisfy { ($0?.count ?? 0) <= Int(entry.size) })
        }
    }

    /// UnRAR has one place for errors. Here every thread has its own.
    @Test func readsSeveralArchivesAtOnce() async throws {
        let damaged = Self.entries + [RawRar("e.txt").with { $0.checksum = 0 }]
        let bad = folder.url.appendingPathComponent("bad.rar"), good = folder.url.appendingPathComponent("good.rar")
        try RawRar.file(damaged).write(to: bad)
        try RawRar.file(Self.entries).write(to: good)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<200 {
                group.addTask {
                    let isGood = number % 2 == 0
                    let reader = RarReader(url: isGood ? good : bad)
                    let entries = try await reader.contents().entries
                    if isGood {
                        #expect(try await reader.extracted(entries).count == entries.count + 1)
                    } else {
                        await #expect(throws: ArchiveError.damaged) { try await reader.extracted(entries) }
                    }
                }
            }
            try await group.waitForAll()
        }
    }
}
