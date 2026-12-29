import ArchiveCore
import ArchiveEngine
#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
import Testing

struct ZipTests {
    static let names = [
        "Türkmençe/çözgüt.txt",
        "Документы/справка.txt",
        "문서/보고서.txt",
    ]

    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private var archive: URL { folder.url.appendingPathComponent("test.zip") }

    private func content(of name: String) -> Data {
        Data(String(repeating: "\(name) - OmniDocs\n", count: 5_000).utf8)
    }

    /// Positions inside an entry of the table of contents, counted from its signature.
    private enum DirectoryOffset {
        static let packedSize = 20
        static let size = 24
    }

    private func overwriteFirstDirectoryField(at offset: Int, with value: UInt32) throws {
        var bytes = try Data(contentsOf: archive)
        let signature = try #require(bytes.range(of: Data([0x50, 0x4B, 0x01, 0x02])))
        let start = signature.lowerBound + offset
        bytes.replaceSubrange(start..<start + 4, with: withUnsafeBytes(of: value.littleEndian) { Data($0) })
        try bytes.write(to: archive)
    }

    private func writeArchive(password: String?, level: ZipWriter.Level = .normal) async throws {
        let writer = ZipWriter(url: archive, password: password, level: level)
        for name in Self.names {
            try await writer.add(content(of: name), at: EntryPath(name))
        }
        try await writer.finish()
    }

    @Test(arguments: ZipWriter.Level.allCases)
    func readsBackWhatItWrote(level: ZipWriter.Level) async throws {
        try await writeArchive(password: nil, level: level)

        let reader = ZipReader(url: archive)
        let entries = try await reader.entries()
        #expect(entries.map(\.path) == Self.names)
        for entry in entries {
            #expect(entry.kind == .file)
            #expect(entry.protection == .none)
            #expect(try await reader.data(for: entry) == content(of: entry.path))
        }
    }

    @Test func protectsWithAES256() async throws {
        try await writeArchive(password: "şäher 도시 2026")

        let reader = ZipReader(url: archive)
        let entries = try await reader.entries()
        #expect(entries.count == Self.names.count)
        for entry in entries {
            #expect(entry.protection == .aes(bits: 256))
            #expect(try await reader.data(for: entry, password: "şäher 도시 2026") == content(of: entry.path))
        }
    }

    @Test func refusesMissingAndWrongPasswords() async throws {
        try await writeArchive(password: "right")

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().last)
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.data(for: entry) }
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.data(for: entry, password: "wrong") }
        // A failed attempt must not block the next one.
        #expect(try await reader.data(for: entry, password: "right") == content(of: entry.path))
    }

    /// Names and sizes stay readable in a protected ZIP. The content and its checksums must not.
    /// Nothing is compressed here, because compression alone would already hide the text.
    @Test(arguments: [nil, "secret"] as [String?])
    func onlyThePasswordHidesTheContent(password: String?) async throws {
        let secret = Data("The code is 482913.".utf8)
        let writer = ZipWriter(url: archive, password: password, level: .store)
        try await writer.add(secret, at: EntryPath("note.txt"))
        try await writer.finish()

        let bytes = try Data(contentsOf: archive)
        let checksum = withUnsafeBytes(of: crc32(secret).littleEndian) { Data($0) }
        #expect((bytes.range(of: secret) == nil) == (password != nil))
        #expect((bytes.range(of: checksum) == nil) == (password != nil))
        #if canImport(CryptoKit)
        #expect(bytes.range(of: Data(SHA256.hash(data: secret))) == nil)
        #expect(bytes.range(of: Data(Insecure.SHA1.hash(data: secret))) == nil)
        #endif
    }

    @Test func rejectsPasswordsThatWouldBeCutOff() async throws {
        let writer = ZipWriter(url: archive, password: String(repeating: "a", count: 129))
        await #expect(throws: ArchiveError.passwordTooLong) {
            try await writer.add(Data("x".utf8), at: EntryPath("x.txt"))
        }
    }

    @Test func removesTheFileWhenWritingIsCancelled() async throws {
        let writer = ZipWriter(url: archive)
        try await writer.add(content(of: "first.txt"), at: EntryPath("first.txt"))
        #expect(FileManager.default.fileExists(atPath: archive.path))

        let second = content(of: "second.txt")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await writer.add(second, at: EntryPath("second.txt"))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
        await #expect(throws: ArchiveError.cannotWrite) { try await writer.finish() }
    }

    @Test func detectsDamage() async throws {
        try await writeArchive(password: nil, level: .store)
        var bytes = try Data(contentsOf: archive)
        bytes[2_000] ^= 0xFF
        try bytes.write(to: archive)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().first)
        await #expect(throws: ArchiveError.damaged) { try await reader.data(for: entry) }
    }

    @Test func detectsChangesInProtectedFiles() async throws {
        try await writeArchive(password: "right", level: .store)
        var bytes = try Data(contentsOf: archive)
        bytes[2_000] ^= 0xFF
        try bytes.write(to: archive)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().first)
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.data(for: entry, password: "right") }
    }

    /// A packed size smaller than the encryption header made older minizip versions write past the buffer.
    @Test func survivesAnImpossiblePackedSize() async throws {
        try await writeArchive(password: "right", level: .store)
        try overwriteFirstDirectoryField(at: DirectoryOffset.packedSize, with: 12)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().first)
        await #expect(throws: ArchiveError.self) { try await reader.data(for: entry, password: "right") }
    }

    @Test func noticesAFalseSize() async throws {
        try await writeArchive(password: nil)
        try overwriteFirstDirectoryField(at: DirectoryOffset.size, with: 10)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().first)
        await #expect(throws: ArchiveError.damaged) { try await reader.data(for: entry) }
    }

    @Test func stopsAtTheMemoryLimit() async throws {
        try await writeArchive(password: nil)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.entries().first)
        await #expect(throws: ArchiveError.tooLarge) { try await reader.data(for: entry, limit: 1_000) }
    }

    @Test func refusesFilesThatAreNotArchives() async throws {
        try Data("not an archive".utf8).write(to: archive)
        await #expect(throws: ArchiveError.self) { try await ZipReader(url: archive).entries() }
        let missing = folder.url.appendingPathComponent("missing.zip")
        await #expect(throws: ArchiveError.cannotOpen) { try await ZipReader(url: missing).entries() }
    }

    /// 7-Zip writes AE-2 and its own name encoding. The sample was made with 7-Zip on Windows.
    @Test func readsProtectedArchivesFromSevenZip() async throws {
        let reader = ZipReader(url: Sample.url("sevenzip-aes256.zip"))
        let entries = try await reader.entries().filter { $0.kind == .file }
        #expect(Set(entries.map(\.path)) == Set(Self.names))
        for entry in entries {
            #expect(entry.protection == .aes(bits: 256))
            let text = try await String(decoding: reader.data(for: entry, password: Sample.password), as: UTF8.self)
            #expect(text == "OmniDocs sample: \(entry.path)\n")
        }
    }

    /// The build job opens this file with 7-Zip, so the proof does not rest on our own reader.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SAMPLE_DIR"] != nil))
    func writesSampleForSevenZip() async throws {
        let directory = try #require(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let url = URL(fileURLWithPath: directory).appendingPathComponent("aes256.zip")
        let writer = ZipWriter(url: url, password: Sample.password, level: .smallest)
        for name in Self.names {
            try await writer.add(content(of: name), at: EntryPath(name))
        }
        try await writer.finish()
    }
}
