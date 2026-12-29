import ArchiveCore
import ArchiveEngine
import Foundation
import Testing

struct RarTests {
    @Test(arguments: ["rar4-password.rar", "rar5-password.rar"])
    func opensProtectedArchives(name: String) async throws {
        let reader = RarReader(url: Sample.url(name), password: Sample.password)
        let entry = try await firstProtectedFile(in: reader)
        #expect(try await reader.data(for: entry).count == Int(entry.size))
    }

    @Test(arguments: ["rar4-password.rar", "rar5-password.rar"])
    func refusesMissingAndWrongPasswords(name: String) async throws {
        let withoutPassword = RarReader(url: Sample.url(name))
        let entry = try await firstProtectedFile(in: withoutPassword)
        await #expect(throws: ArchiveError.passwordRequired) { try await withoutPassword.data(for: entry) }

        let wrongPassword = RarReader(url: Sample.url(name), password: "wrong")
        await #expect(throws: ArchiveError.wrongPassword) { try await wrongPassword.data(for: entry) }
    }

    @Test func asksForThePasswordWhenEvenTheNamesAreHidden() async throws {
        let url = Sample.url("rar5-hidden-names.rar")
        await #expect(throws: ArchiveError.passwordRequired) { try await RarReader(url: url).entries() }
        await #expect(throws: ArchiveError.wrongPassword) {
            try await RarReader(url: url, password: "wrong").entries()
        }
        let entries = try await RarReader(url: url, password: Sample.password).entries()
        #expect(!entries.isEmpty)
    }

    /// Checksums come from the test suite of libarchive, where this archive was made.
    @Test func joinsAllPartsOfAnArchive() async throws {
        let reader = RarReader(url: Sample.url("multipart.part01.rar"))
        #expect(try await reader.volumes().count == 8)

        let entries = try await reader.entries()
        #expect(entries.map { URL(fileURLWithPath: $0.path).lastPathComponent } == ["bsdcat_test", "bsdtar_test"])
        for (entry, checksum) in zip(entries, [0x3527_7473, 0xE596_65F8] as [UInt32]) {
            #expect(try await crc32(reader.data(for: entry)) == checksum)
        }
    }

    @Test func noticesAMissingPart() async throws {
        let folder = try TemporaryFolder()
        for part in 1...7 {
            let name = "multipart.part0\(part).rar"
            try FileManager.default.copyItem(at: Sample.url(name), to: folder.url.appendingPathComponent(name))
        }
        let whole = try await RarReader(url: Sample.url("multipart.part01.rar")).entries()
        let last = try #require(whole.last)

        let incomplete = RarReader(url: folder.url.appendingPathComponent("multipart.part01.rar"))
        await #expect(throws: ArchiveError.damaged) { try await incomplete.data(for: last) }
        withExtendedLifetime(folder) {}
    }

    /// In this sample another protected file comes first.
    @Test func readsAnOpenFileWithoutThePassword() async throws {
        let reader = RarReader(url: Sample.url("rar5-password.rar"))
        let entry = try #require(try await reader.entries().last { $0.kind == .file && $0.protection == .none })
        #expect(try await reader.data(for: entry).count == Int(entry.size))
    }

    @Test func refusesFilesThatAreNotArchives() async throws {
        let missing = Sample.url("missing.rar")
        await #expect(throws: ArchiveError.cannotOpen) { try await RarReader(url: missing).entries() }
        await #expect(throws: ArchiveError.cannotOpen) { try await RarReader(url: Sample.url("README.md")).entries() }
    }

    private func firstProtectedFile(in reader: RarReader) async throws -> ArchiveEntry {
        let entries = try await reader.entries()
        return try #require(entries.first { $0.kind == .file && $0.protection == .rar && $0.size > 0 })
    }
}
