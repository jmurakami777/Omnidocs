import ArchiveCore
import Foundation
import Testing

struct ArchiveTreeTests {
    private func entry(
        _ id: Int64, _ path: String, _ kind: ArchiveEntry.Kind = .file, size: Int64 = 10,
        protection: ArchiveEntry.Protection = .none
    ) -> ArchiveEntry {
        ArchiveEntry(
            id: id, path: path, kind: kind, size: kind == .file ? size : 0,
            modified: Date(timeIntervalSince1970: Double(id)), protection: protection
        )
    }

    private func names(_ tree: ArchiveTree, _ folder: Int? = nil) -> [String] {
        tree.children(of: folder).map(\.name)
    }

    @Test func buildsFoldersThatAreNotStored() throws {
        let tree = try ArchiveTree([
            entry(0, "문서/보고서.txt", size: 100),
            entry(1, "문서/2026/справка.txt", size: 20, protection: .aes(bits: 256)),
            entry(2, "readme.txt", size: 3),
        ])
        #expect(names(tree) == ["문서", "readme.txt"])
        #expect(tree.fileCount == 3)
        #expect(tree.isProtected)

        let folder = try #require(tree.children(of: nil).first)
        #expect(folder.isFolder)
        #expect(folder.size == 120)
        #expect(folder.isProtected)
        #expect(names(tree, folder.id) == ["보고서.txt", "2026"])

        let inner = try #require(tree.children(of: folder.id).last)
        #expect(tree.path(to: inner.id) == ["문서", "2026"])
        #expect(names(tree, inner.id) == ["справка.txt"])
    }

    @Test func usesStoredFoldersOnlyOnce() throws {
        let tree = try ArchiveTree([
            entry(0, "a/b.txt"), entry(1, "a/", .folder), entry(2, "empty/", .folder), entry(3, "a/c/", .folder),
        ])
        #expect(names(tree) == ["a", "empty"])
        let first = try #require(tree.children(of: nil).first)
        #expect(first.modified == Date(timeIntervalSince1970: 1))
        #expect(names(tree, first.id) == ["b.txt", "c"])
        #expect(tree.fileCount == 1)
    }

    /// Both copies are shown, and a folder may have the name of a file.
    @Test func keepsEqualPathsApart() throws {
        let tree = try ArchiveTree([
            entry(0, "a.txt", size: 1), entry(1, "a.txt", size: 2), entry(2, "a.txt/b", size: 3),
        ])
        #expect(names(tree) == ["a.txt", "a.txt", "a.txt"])
        #expect(tree.children(of: nil).map(\.size) == [1, 2, 3])
        #expect(Set(tree.children(of: nil).map(\.id)).count == 3)
    }

    @Test func leavesOutLinksAndUnsafePaths() throws {
        let deep = Array(repeating: "x", count: 200).joined(separator: "/")
        let tree = try ArchiveTree([
            entry(0, "../evil.txt"), entry(1, "link", .link), entry(2, "/etc/passwd"), entry(3, "ok.txt"),
            entry(4, deep),
        ])
        #expect(names(tree) == ["ok.txt"])
        #expect(tree.rejected.map(\.id) == [0, 1, 2, 4])
    }

    @Test func collectsWhatBelongsToASelection() throws {
        let entries = [
            entry(0, "a/1.txt"), entry(1, "b.txt"), entry(2, "a/c/2.txt"), entry(3, "a/empty/", .folder),
            entry(4, "../x"),
        ]
        let tree = try ArchiveTree(entries)
        let folder = try #require(tree.children(of: nil).first)
        #expect(tree.entries(in: [folder.id]).map(\.id) == [0, 2, 3])
        #expect(tree.entries(in: [folder.id, folder.id]).count == 3)
        #expect(tree.allEntries.map(\.id) == [0, 1, 2, 3])
        #expect(tree.entries(in: [99]).isEmpty)
        #expect(tree.children(of: 99).isEmpty)
        #expect(tree.node(99) == nil)
        #expect(tree.path(to: 99).isEmpty)
    }

    @Test func handlesManyFilesQuickly() throws {
        let entries = (0..<100_000).map { entry(Int64($0), "folder \($0 % 100)/part \($0 % 1_000)/file \($0).txt") }
        let start = ContinuousClock.now
        let tree = try ArchiveTree(entries)
        #expect(tree.fileCount == 100_000)
        #expect(ContinuousClock.now - start < .seconds(20))
    }

    /// Each path brings many folders of its own, so a small file could fill the memory.
    @Test func refusesTooManyFolders() throws {
        let deep = Array(repeating: "a", count: 90).joined(separator: "/")
        let entries = (0..<50).map { entry(Int64($0), "\($0)/\(deep)") }
        #expect(throws: ArchiveError.tooManyFiles) { try ArchiveTree(entries, limit: 1_000) }
        #expect(try ArchiveTree(Array(entries.prefix(10)), limit: 1_000).fileCount == 10)
        #expect(ArchiveTree().isEmpty)
    }

    @Test func warnsBeforeLargeArchives() {
        let limits = ArchiveLimits(files: 2, size: 1_000_000_000, ratio: 100)
        let small = entry(0, "a", size: 50_000_000), large = entry(1, "b", size: 900_000_000)
        #expect(limits.warning(for: [small], packed: 10) == nil)
        #expect(limits.warning(for: [large], packed: 800_000_000) == nil)
        #expect(limits.warning(for: [large], packed: 1_000) == .suspicious(size: 900_000_000, packed: 1_000))
        #expect(limits.warning(for: [large, large], packed: 900_000_000) == .large(1_800_000_000))
        #expect(limits.warning(for: [small, small, small], packed: 90_000_000) == .manyFiles(3))
        // False sizes must not crash the sum.
        let huge = entry(2, "c", size: .max), negative = entry(3, "d", size: -5)
        #expect(limits.warning(for: [huge, huge, negative], packed: 1) == .suspicious(size: .max, packed: 1))
    }
}
