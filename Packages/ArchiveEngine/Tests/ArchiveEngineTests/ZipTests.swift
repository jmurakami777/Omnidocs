import ArchiveCore
import ArchiveEngine
#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
import Testing

struct ZipTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private var archive: URL { folder.url.appendingPathComponent("test.zip") }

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

    private func writeArchive(password: String?, level: CompressionLevel = .normal) async throws {
        let writer = ZipWriter(url: archive, password: password, level: level)
        for name in Sample.names {
            try await writer.add(Sample.content(of: name), at: EntryPath(name))
        }
        try await writer.finish()
    }

    @Test(arguments: CompressionLevel.allCases)
    func readsBackWhatItWrote(level: CompressionLevel) async throws {
        try await writeArchive(password: nil, level: level)

        let reader = ZipReader(url: archive)
        let contents = try await reader.contents()
        #expect(contents.entries.map(\.path) == Sample.names)
        #expect(contents.nameEncoding == nil)
        #expect(contents.entries.allSatisfy { $0.kind == .file && $0.protection == .none })
        let files = try await reader.extracted(contents.entries)
        #expect(files.count == 6) // each in a folder of its own
        for name in Sample.names { #expect(files[name] == Sample.content(of: name)) }
    }

    @Test func protectsWithAES256() async throws {
        try await writeArchive(password: "şäher 도시 2026")

        let reader = ZipReader(url: archive)
        let entries = try await reader.contents().entries
        #expect(entries.count == Sample.names.count)
        #expect(entries.allSatisfy { $0.protection == .aes(bits: 256) })
        let files = try await reader.extracted(entries, password: "şäher 도시 2026")
        for name in Sample.names { #expect(files[name] == Sample.content(of: name)) }
    }

    @Test func refusesMissingAndWrongPasswords() async throws {
        try await writeArchive(password: "right")

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.contents().entries.last)
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.data(entry) }
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.data(entry, password: "") }
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.data(entry, password: "wrong") }
        // A failed attempt must not block the next one.
        #expect(try await reader.data(entry, password: "right") == Sample.content(of: entry.path))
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
        try await writer.add(Sample.content(of: "first.txt"), at: EntryPath("first.txt"))
        #expect(FileManager.default.fileExists(atPath: archive.path))

        let second = Sample.content(of: "second.txt")
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await writer.add(second, at: EntryPath("second.txt"))
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: archive.path))
        await #expect(throws: ArchiveError.cannotWrite) { try await writer.finish() }
    }

    @Test func stopsExtractingWhenCancelled() async throws {
        try await writeArchive(password: nil)
        let reader = ZipReader(url: archive)
        let entries = try await reader.contents().entries
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.extracted(entries)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        // The reader is still good.
        #expect(try await reader.extracted(entries).count == 6)
    }

    @Test func detectsDamage() async throws {
        try await writeArchive(password: nil, level: .store)
        var bytes = try Data(contentsOf: archive)
        bytes[2_000] ^= 0xFF
        try bytes.write(to: archive)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.contents().entries.first)
        let target = try TemporaryFolder()
        await #expect(throws: ArchiveError.damaged) {
            try await reader.extract([entry], to: target.url) { _ in }
        }
        // The folder is there, the broken file is not.
        #expect(try target.content().keys.sorted() == ["Türkmençe"])
    }

    @Test func detectsChangesInProtectedFiles() async throws {
        try await writeArchive(password: "right", level: .store)
        var bytes = try Data(contentsOf: archive)
        bytes[2_000] ^= 0xFF
        try bytes.write(to: archive)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.contents().entries.first)
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.data(entry, password: "right") }
    }

    /// A packed size smaller than the encryption header made older minizip versions write past the buffer.
    @Test func survivesAnImpossiblePackedSize() async throws {
        try await writeArchive(password: "right", level: .store)
        try overwriteFirstDirectoryField(at: DirectoryOffset.packedSize, with: 12)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.contents().entries.first)
        await #expect(throws: ArchiveError.self) { try await reader.data(entry, password: "right") }
    }

    /// The limits rely on the stated size, so a file must not become larger.
    @Test func noticesAFalseSize() async throws {
        try await writeArchive(password: nil)
        try overwriteFirstDirectoryField(at: DirectoryOffset.size, with: 10)

        let reader = ZipReader(url: archive)
        let entry = try #require(try await reader.contents().entries.first)
        await #expect(throws: ArchiveError.damaged) { try await reader.data(entry) }
    }

    @Test func refusesFilesThatAreNotArchives() async throws {
        try Data("not an archive".utf8).write(to: archive)
        await #expect(throws: ArchiveError.self) { try await ZipReader(url: archive).contents() }
        let missing = folder.url.appendingPathComponent("missing.zip")
        await #expect(throws: ArchiveError.cannotOpen) { try await ZipReader(url: missing).contents() }
    }

    /// 7-Zip writes AE-2 and its own name encoding. The sample was made with 7-Zip on Windows.
    @Test func readsProtectedArchivesFromSevenZip() async throws {
        let reader = ZipReader(url: Sample.url("sevenzip-aes256.zip"))
        let entries = try await reader.contents().entries
        let files = entries.filter { $0.kind == .file }
        #expect(Set(files.map(\.path)) == Set(Sample.names))
        #expect(files.allSatisfy { $0.protection == .aes(bits: 256) })
        let extracted = try await reader.extracted(entries, password: Sample.password)
        for name in Sample.names { #expect(extracted[name] == Data("OmniDocs sample: \(name)\n".utf8)) }
    }
}
