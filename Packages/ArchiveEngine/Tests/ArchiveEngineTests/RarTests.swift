import ArchiveCore
import ArchiveEngine
import Foundation
import Testing

struct RarTests {
    @Test(arguments: ["rar4-password.rar", "rar5-password.rar"])
    func opensProtectedArchives(name: String) async throws {
        let reader = RarReader(url: Sample.url(name))
        let entry = try await firstProtectedFile(in: reader)
        #expect(try await reader.data(entry, password: Sample.password)?.count == Int(entry.size))
    }

    @Test(arguments: ["rar4-password.rar", "rar5-password.rar"])
    func refusesMissingAndWrongPasswords(name: String) async throws {
        let reader = RarReader(url: Sample.url(name))
        let entry = try await firstProtectedFile(in: reader)
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.data(entry) }
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.data(entry, password: "") }
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.data(entry, password: "wrong") }
        // The next attempt starts anew.
        #expect(try await reader.data(entry, password: Sample.password)?.count == Int(entry.size))
    }

    @Test func asksForThePasswordWhenEvenTheNamesAreHidden() async throws {
        let reader = RarReader(url: Sample.url("rar5-hidden-names.rar"))
        await #expect(throws: ArchiveError.passwordRequired) { try await reader.contents() }
        await #expect(throws: ArchiveError.wrongPassword) { try await reader.contents(password: "wrong") }
        let entries = try await reader.contents(password: Sample.password).entries
        #expect(!entries.isEmpty)
        let files = try await reader.extracted(entries, password: Sample.password)
        #expect(files.count >= entries.count)
    }

    /// In this sample another protected file comes first.
    @Test func readsAnOpenFileWithoutThePassword() async throws {
        let reader = RarReader(url: Sample.url("rar5-password.rar"))
        let entries = try await reader.contents().entries
        let entry = try #require(entries.last { $0.kind == .file && $0.protection == .none })
        #expect(try await reader.data(entry)?.count == Int(entry.size))
    }

    @Test func refusesFilesThatAreNotArchives() async throws {
        let missing = RarReader(url: Sample.url("missing.rar")), text = RarReader(url: Sample.url("README.md"))
        await #expect(throws: ArchiveError.cannotOpen) { try await missing.contents() }
        await #expect(throws: ArchiveError.notAnArchive) { try await text.contents() }
        await #expect(throws: ArchiveError.notAnArchive) { try await Archiver().reader(for: Sample.url("README.md")) }
    }

    @Test func isChosenForRarFiles() async throws {
        let reader = try await Archiver().reader(for: Sample.url("rar5-password.rar"))
        #expect(reader is RarReader)
    }

    // MARK: Several parts

    /// The checksums come from the test suite of libarchive, where this archive was made.
    @Test(arguments: ["multipart.part01.rar", "multipart.part05.rar"])
    func joinsAllPartsOfAnArchive(name: String) async throws {
        let reader = RarReader(url: Sample.url(name))
        let contents = try await reader.contents()
        #expect(contents.packedSize == 116_728) // all eight parts

        let entries = contents.entries
        #expect(entries.map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["bsdcat_test", "bsdtar_test"])
        for (entry, checksum) in zip(entries, [0x3527_7473, 0xE596_65F8] as [UInt32]) {
            #expect(try await crc32(#require(reader.data(entry))) == checksum)
        }
    }

    @Test func noticesAMissingPart() async throws {
        let folder = try folder(withParts: 1...7)
        let incomplete = RarReader(url: folder.url.appendingPathComponent("multipart.part01.rar"))
        await #expect(throws: ArchiveError.missingPart("multipart.part08.rar")) { try await incomplete.contents() }

        // Also when it disappears after the archive was listed.
        let whole = try self.folder(withParts: 1...8)
        let reader = RarReader(url: whole.url.appendingPathComponent("multipart.part01.rar"))
        let last = try #require(try await reader.contents().entries.last)
        try FileManager.default.removeItem(at: whole.url.appendingPathComponent("multipart.part08.rar"))
        await #expect(throws: ArchiveError.missingPart("multipart.part08.rar")) { try await reader.data(last) }
    }

    @Test func asksForTheFirstPart() async throws {
        let folder = try folder(withParts: 3...4)
        let third = folder.url.appendingPathComponent("multipart.part03.rar")
        await #expect(throws: ArchiveError.missingPart("multipart.part01.rar")) {
            try await RarReader(url: third).contents()
        }
    }

    /// Nobody can tell what the other parts are called.
    @Test(arguments: ["multipart.part01.rar", "multipart.part03.rar"])
    func asksForTheOtherPartsOfARenamedOne(name: String) async throws {
        let folder = try TemporaryFolder(), renamed = folder.url.appendingPathComponent("renamed.rar")
        try FileManager.default.copyItem(at: Sample.url(name), to: renamed)
        await #expect(throws: ArchiveError.missingPart(nil)) { try await RarReader(url: renamed).contents() }
    }

    // MARK: Files that are packed as one block

    /// The checksums come from the test suite of libarchive.
    private static let solid: [(name: String, checksum: UInt32)] = [
        ("cebula.txt", 0x7E5E_C49E), ("test.bin", 0x7CCA_70CD), ("test1.bin", 0x7E13_B2C6),
        ("test2.bin", 0xF166_AFCB), ("test3.bin", 0x9FB1_23D9), ("test4.bin", 0x10C4_3ED4),
        ("test5.bin", 0xB9D1_55F2), ("test6.bin", 0x36A4_48FF), ("elf-Linux-ARMv7-ls", 0x886F_91EB),
    ]

    @Test func extractsSolidArchives() async throws {
        let reader = RarReader(url: Sample.url("solid.part01.rar"))
        let entries = try await reader.contents().entries
        #expect(entries.map(\.path) == Self.solid.map(\.name))

        let files = try await reader.extracted(entries)
        #expect(files.count == entries.count)
        for (name, checksum) in Self.solid { #expect(files[name]??.checksum == checksum, "\(name)") }
        // Everything before it has to be unpacked as well, but only this file is written.
        #expect(try await reader.extracted([entries[7]]).mapValues { $0?.checksum } == ["test6.bin": 0x36A4_48FF])
    }

    @Test func reportsHowFarItIs() async throws {
        let reader = RarReader(url: Sample.url("solid.part01.rar"))
        let entries = try await reader.contents().entries
        let folder = try TemporaryFolder(), steps = Steps()
        try await reader.extract([entries[7]], to: folder.url) { steps.add($0) }
        let all = steps.all
        #expect(all.last == 1)
        #expect(all == all.sorted())
        // The files before it count as well, because they take the time.
        #expect(try #require(all.first) < 0.5)
    }

    @Test func stopsWhenCancelled() async throws {
        let reader = RarReader(url: Sample.url("solid.part01.rar"))
        let entries = try await reader.contents().entries
        let folder = try TemporaryFolder(), target = folder.url
        let task = Task {
            try await reader.extract(entries, to: target) { done in
                if done > 0.1 { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        let files = try folder.content()
        #expect(!files.isEmpty && files.count < entries.count)
        for (name, data) in files {
            #expect(data?.checksum == Self.solid.first { $0.name == name }?.checksum, "\(name) is not complete")
        }
    }

    // MARK: Helpers

    private func firstProtectedFile(in reader: RarReader) async throws -> ArchiveEntry {
        let entries = try await reader.contents().entries
        return try #require(entries.first { $0.kind == .file && $0.protection == .rar && $0.size > 0 })
    }

    private func folder(withParts parts: ClosedRange<Int>) throws -> TemporaryFolder {
        let folder = try TemporaryFolder()
        for part in parts {
            let name = "multipart.part0\(part).rar"
            try FileManager.default.copyItem(at: Sample.url(name), to: folder.url.appendingPathComponent(name))
        }
        return folder
    }
}

private extension Data {
    var checksum: UInt32 { crc32(self) }
}

/// Collects what an archive reports from its own thread.
private final class Steps: @unchecked Sendable {
    // SAFETY: every access holds the lock.
    private let lock = NSLock()
    private var steps: [Double] = []

    func add(_ step: Double) { lock.withLock { steps.append(step) } }
    var all: [Double] { lock.withLock { steps } }
}
