import ArchiveCore
import ArchiveEngine
import Foundation
import Testing

/// What only some RAR files have: copies, old names, and several parts with different names.
struct RarFormatTests {
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private func write(_ archive: Data, _ name: String = "test.rar") throws -> RarReader {
        let url = folder.url.appendingPathComponent(name)
        try archive.write(to: url)
        return RarReader(url: url)
    }

    @Test func readsNamesDatesAndFolders() async throws {
        let file = RawRar("Şertnama/справка 보고서.txt").with { $0.modified = 1_798_588_800 }
        let reader = try write(RawRar.file([file, RawRar("empty").with { $0.isFolder = true }]))
        let contents = try await reader.contents()
        #expect(contents.nameEncoding == nil)
        #expect(contents.entries.map(\.path) == ["Şertnama/справка 보고서.txt", "empty"])
        #expect(contents.entries.map(\.kind) == [.file, .folder])
        #expect(contents.entries.map(\.modified) == [Date(timeIntervalSince1970: 1_798_588_800), nil])
        #expect(contents.packedSize == Int64(RawRar.file([file, RawRar("empty").with { $0.isFolder = true }]).count))

        let target = try TemporaryFolder()
        try await reader.extract(contents.entries, to: target.url) { _ in }
        #expect(try target.content().keys.sorted() == ["empty", "Şertnama", "Şertnama/справка 보고서.txt"])
        let written = target.url.appendingPathComponent("Şertnama/справка 보고서.txt")
        let date = try FileManager.default.attributesOfItem(atPath: written.path)[.modificationDate] as? Date
        #expect(date == contents.entries[0].modified)
    }

    // MARK: Copies

    @Test(arguments: [false, true])
    func aCopyHasTheContentOfItsOriginal(isSolid: Bool) async throws {
        let original = RawRar("문서/보고서.txt").with { $0.content = Data("Hello".utf8) }
        let copies = [
            RawRar("copy.txt").with {
                $0.redirection = .copy
                $0.target = "문서/보고서.txt"
                $0.declaredSize = 5
            },
            RawRar("hard.txt").with {
                $0.redirection = .hardLink
                $0.target = "문서/보고서.txt"
            },
            RawRar("chain.txt").with {
                $0.redirection = .copy
                $0.target = "copy.txt"
                $0.declaredSize = 5
            },
        ]
        let reader = try write(RawRar.file([original] + copies + [RawRar("last.txt")], isSolid: isSolid))
        let entries = try await reader.contents().entries
        #expect(entries.map(\.size) == [5, 5, 5, 5, 1])
        #expect(entries.allSatisfy { $0.kind == .file })

        let hello = Data("Hello".utf8), last = Data("x".utf8)
        let files = try await reader.extracted(entries)
        #expect(files == [
            "문서": nil, "문서/보고서.txt": hello, "copy.txt": hello, "hard.txt": hello, "chain.txt": hello,
            "last.txt": last,
        ])
        // Alone, without the original.
        #expect(try await reader.extracted([entries[3]]) == ["chain.txt": hello])
        #expect(try await reader.extracted([entries[1], entries[4]]) == ["copy.txt": hello, "last.txt": last])
    }

    @Test func refusesACopyWithoutItsOriginal() async throws {
        let copy = RawRar("copy.txt").with {
            $0.redirection = .copy
            $0.target = "a.txt" // It only comes later.
            $0.declaredSize = 1_000_000
        }
        let reader = try write(RawRar.file([copy, RawRar("a.txt")]))
        let entries = try await reader.contents().entries
        #expect(entries.map(\.size) == [0, 1])
        await #expect(throws: ArchiveError.damaged) { try await reader.data(entries[0]) }
        #expect(try await reader.data(entries[1]) == Data("x".utf8))
    }

    // MARK: Names in old archives

    /// The bytes were made with Python.
    @Test func readsNamesFromOldTools() async throws {
        let korean: [UInt8] = [0xBA, 0xB8, 0xB0, 0xED, 0xBC, 0xAD, 0x2E, 0x74, 0x78, 0x74]
        let russian: [UInt8] = [0x91, 0xAF, 0xE0, 0xA0, 0xA2, 0xAA, 0xA0, 0x2E, 0x74, 0x78, 0x74]
        let samples: [(bytes: [UInt8], encoding: NameEncoding, name: String)] = [
            (korean, .korean, "보고서.txt"), (russian, .russianDOS, "Справка.txt"),
            (Array("Şertnama.txt".utf8), .unicode, "Şertnama.txt"),
        ]
        for sample in samples {
            let reader = try write(RawRar.oldFile([RawRar(bytes: sample.bytes), RawRar("plain.txt")]))
            let contents = try await reader.contents()
            #expect(contents.nameEncoding == sample.encoding)
            #expect(contents.entries.map(\.path) == [sample.name, "plain.txt"])
            #expect(try await reader.extracted(contents.entries).keys.sorted() == [sample.name, "plain.txt"].sorted())
        }
    }

    /// The second byte of this letter is the sign that separates folders. The user chooses the encoding.
    @Test func doesNotSplitJapaneseLetters() async throws {
        let reader = try write(RawRar.oldFile([RawRar(bytes: [0x95, 0x5C, 0x2E, 0x74, 0x78, 0x74])]))
        let entries = try await reader.contents(encoding: .japanese).entries
        #expect(entries.map(\.path) == ["表.txt"])
        #expect(try await reader.extracted(entries).keys.sorted() == ["表.txt"])
    }

    @Test func readsFoldersOfOldArchives() async throws {
        let entries = [RawRar("a").with { $0.isFolder = true }, RawRar("a\\b.txt")]
        let reader = try write(RawRar.oldFile(entries))
        let files = try await reader.extracted(reader.contents().entries)
        #expect(files == ["a": nil, "a/b.txt": Data("x".utf8)])
    }

    // MARK: Several parts

    private static let whole = Data("Hello World".utf8)
    private static let beginning = RawRar("a.txt").with {
        $0.content = Data("Hello ".utf8)
        $0.declaredSize = 11
        $0.goesOn = true
    }
    private static let rest = RawRar("a.txt").with {
        $0.content = Data("World".utf8)
        $0.declaredSize = 11
        $0.checksum = crc32(whole)
        $0.beginsEarlier = true
    }

    @Test(arguments: ["new.part1.rar", "new.part2.rar", "old.rar", "old.r00"])
    func opensWithAnyPart(name: String) async throws {
        _ = try write(RawRar.file([Self.beginning], part: 0, hasNext: true), "new.part1.rar")
        _ = try write(RawRar.file([Self.rest, RawRar("b.txt")], part: 1), "new.part2.rar")
        _ = try write(RawRar.oldFile([Self.beginning], part: 0, hasNext: true), "old.rar")
        _ = try write(RawRar.oldFile([Self.rest, RawRar("b.txt")], part: 1), "old.r00")

        let reader = RarReader(url: folder.url.appendingPathComponent(name))
        let entries = try await reader.contents().entries
        #expect(entries.map(\.path) == ["a.txt", "b.txt"])
        #expect(entries.map(\.size) == [11, 1])
        #expect(try await reader.extracted(entries) == ["a.txt": Self.whole, "b.txt": Data("x".utf8)])
        // The file that lies in both parts has to be skipped here.
        #expect(try await reader.data(entries[1]) == Data("x".utf8))
    }

    /// Without this mark nobody would notice that something is missing.
    @Test func noticesThatMorePartsFollow() async throws {
        let new = try write(RawRar.file([RawRar("a.txt")], part: 0, hasNext: true), "new.part1.rar")
        await #expect(throws: ArchiveError.missingPart("new.part2.rar")) { try await new.contents() }
        let old = try write(RawRar.oldFile([RawRar("a.txt")], part: 0, hasNext: true), "old.rar")
        await #expect(throws: ArchiveError.missingPart("old.r00")) { try await old.contents() }
    }
}
