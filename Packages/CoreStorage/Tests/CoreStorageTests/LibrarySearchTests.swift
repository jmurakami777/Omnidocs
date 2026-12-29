@testable import CoreStorage
import Foundation
import StorageCore
import StorageTestSupport
import Synchronization
import Testing

struct LibrarySearchTests {
    private let folder: TemporaryFolder
    private let library: Library

    init() async throws {
        folder = try TemporaryFolder()
        library = try await Self.open(folder)
    }

    private static func open(
        _ folder: TemporaryFolder, _ texts: [any TextSource] = [PlainTextSource(limit: 1_000)]
    ) async throws -> Library {
        try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support"), texts: texts
        )
    }

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    /// Waits until all files have been read.
    private func search(
        _ text: String, in folder: FilePath? = nil, filter: FileFilter = FileFilter(), _ library: Library? = nil
    ) async throws -> SearchResults {
        let library = library ?? self.library
        for try await results in library.search(for: text, in: folder, filter: filter) where results.isComplete {
            return results
        }
        throw StorageError.searchUnavailable
    }

    private func found(_ text: String, in folder: FilePath? = nil) async throws -> [String] {
        try await search(text, in: folder).hits.map(\.item.path.string)
    }

    // MARK: Finding

    @Test func findsNamesAndTexts() async throws {
        try folder.file("Documents/Справка о проекте.txt", "Пример текста: ёж, подъезд.")
        try folder.file("Documents/x/보고서.txt", "예시 회의 문서입니다.")
        try folder.file("Documents/x/Çözgüt.csv", "Möhüm;1\nIkinji;2")
        // Not a text, whatever it contains.
        try folder.file("Documents/회의 자료/photo.png", "подъезд")

        #expect(try await found("справка") == ["Справка о проекте.txt"])
        #expect(try await found("ПОДЪЕЗД") == ["Справка о проекте.txt"])
        #expect(try await found("еж") == ["Справка о проекте.txt"])
        // Two syllables are shorter than the parts the index is made of. A name counts more than a text.
        #expect(try await found("회의") == ["회의 자료", "x/보고서.txt"])
        #expect(try await found("cozgut") == ["x/Çözgüt.csv"])
        #expect(try await found("ikinji  MOHUM") == ["x/Çözgüt.csv"])
        #expect(try await found("проекте текст") == ["Справка о проекте.txt"])
        #expect(try await found("möhüm подъезд").isEmpty)
        #expect(try await found("  ").isEmpty)
    }

    @Test func showsWhereTheWordIs() async throws {
        try folder.file("Documents/a.txt", "Начало. " + String(repeating: "слово ", count: 50) + "Çözgüt taslamasy")
        let excerpt = try #require(try await search("ÇÖZGÜT").hits.first?.excerpt)
        #expect(excerpt.text == "…слово слово слово слово Çözgüt taslamasy")
        #expect(excerpt.pieces.filter(\.isMatch).map(\.text) == ["Çözgüt"])
        // The name is enough here.
        #expect(try await search("a.txt").hits.first?.excerpt == nil)
    }

    @Test func staysInTheChosenFolder() async throws {
        for name in ["a/1.txt", "a/b/2.txt", "a 2/3.txt", "ab/4.txt", "a0/5.txt", "6.txt"] {
            try folder.file("Documents/\(name)", "möhüm")
        }
        #expect(try await Set(found("möhüm", in: path("a"))) == ["a/1.txt", "a/b/2.txt"])
        #expect(try await found("möhüm", in: path("a/b")) == ["a/b/2.txt"])
        #expect(try await found("möhüm").count == 6)
        #expect(try await found("möhüm", in: path("missing")).isEmpty)
    }

    /// These signs have a meaning in databases.
    @Test(arguments: ["\"цитата\"", "100%", "a_b", "x*", "'; DROP TABLE file; --", "NOT", "(", "a\"b"])
    func signsAreOnlySigns(text: String) async throws {
        try folder.file("Documents/1.txt", "Hier: \(text) Ende")
        try folder.file("Documents/2.txt", "цитата 100 aXb x DROP TABLE file ab")
        #expect(try await found(text) == ["1.txt"])
    }

    @Test func namesComeFirstAndThenTheNewest() async throws {
        let files = ["old.txt": 3.0, "new.txt": 1.0, "möhüm.txt": 9.0]
        for (name, days) in files {
            let file = try folder.file("Documents/\(name)", "möhüm")
            let date = Date.now.addingTimeInterval(-days * 86_400)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: file.path)
        }
        #expect(try await found("möhüm") == ["möhüm.txt", "new.txt", "old.txt"])
    }

    @Test func aLongListIsCut() async throws {
        for number in 0..<Library.maximumHits { try folder.file("Documents/n\(number).txt") }
        #expect(try await !search("n").hasMore)
        try folder.file("Documents/x/n.txt")
        let results = try await search("n")
        #expect(results.hasMore)
        #expect(results.hits.count == Library.maximumHits)
    }

    /// Otherwise the user would believe that there is none.
    @Test func filtersBeforeTheListIsCut() async throws {
        let file = try folder.file("Documents/z/möhüm.txt")
        try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: file.path)
        for number in 0...Library.maximumHits { try folder.file("Documents/m\(number).txt") }
        #expect(try await !search("m").hits.contains { $0.item.name == "möhüm.txt" })
        try await library.setFavourite(true, for: [path("z/möhüm.txt")])
        let results = try await search("m", filter: FileFilter(isFavourite: true))
        #expect(results.hits.map(\.item.name) == ["möhüm.txt"])
        #expect(!results.hasMore)
    }

    @Test func tellsWhenOnlyTheBeginningWasRead() async throws {
        let library = try await Self.open(folder, [PlainTextSource(limit: 40)])
        try folder.file("Documents/a.txt", "beginning " + String(repeating: "x", count: 50) + " end")
        try folder.file("Documents/b.txt", "end")
        #expect(try await search("beginning", library).hits.count == 1)
        let results = try await search("end", library)
        #expect(results.hits.map(\.item.name) == ["b.txt"])
        #expect(results.partlyRead == 1)
    }

    // MARK: Changes

    @Test(.timeLimit(.minutes(1))) func followsChanges() async throws {
        var step = 0
        for try await results in library.search(for: "möhüm", in: nil, filter: FileFilter())
        where results.isComplete {
            let names = results.hits.map(\.item.name)
            switch step {
            case 0:
                #expect(names.isEmpty)
                try folder.file("Documents/a.txt", "Möhüm")
                try await library.refresh()
            case 1:
                #expect(names == ["a.txt"])
                _ = try await library.rename(path("a.txt"), to: "b.txt")
            case 2:
                #expect(names == ["b.txt"])
                try folder.file("Documents/b.txt", "Another text")
                try await library.refresh()
            default:
                #expect(names.isEmpty)
                return
            }
            step += 1
        }
    }

    /// What the user deletes must not live on in the index.
    @Test func aDeletedTextLeavesNoTrace() async throws {
        try folder.file("Documents/x/a.txt", "Gizlin maglumat 12345")
        try folder.file("Documents/b.txt", "Other")
        #expect(try await found("maglumat") == ["x/a.txt"])
        try await library.moveToTrash([path("x")])

        #expect(try library.indexer.index.textSize() == "Other".utf8.count)
        let files = folder.url.appendingPathComponent("Support/Search")
        for name in try FileManager.default.contentsOfDirectory(atPath: files.path) {
            let bytes = try Data(contentsOf: files.appendingPathComponent(name))
            for text in ["Gizlin maglumat", "gizlin maglumat"] { #expect(bytes.range(of: Data(text.utf8)) == nil) }
        }

        #expect(try await found("maglumat").isEmpty)
        try await library.restore(library.trash())
        #expect(try await found("maglumat") == ["x/a.txt"])
    }

    // MARK: Outside the app

    @Test func searchesInAddedFolders() async throws {
        try folder.file("Cloud/sub/a.txt", "möhüm")
        let place = try await library.addPlace(folder.url.appendingPathComponent("Cloud"))
        let single = try await library.receive(folder.file("Mail/b.txt", "möhüm"))
        try folder.file("Mail/c.txt", "möhüm")
        let hits = try await search("möhüm").hits.map(\.item.path)
        #expect(Set(hits) == [place.appending("sub").appending("a.txt"), single])

        guard case .outside(let id) = place.place else { return #expect(Bool(false), "not outside") }
        try await library.removePlace(id)
        #expect(try library.indexer.index.textSize() == "möhüm".utf8.count)
        #expect(try await search("möhüm").hits.map(\.item.path) == [single])
    }

    /// Another app can delete a file at any time.
    @Test func forgetsWhatIsGone() async throws {
        let single = try folder.file("Mail/b.txt", "möhüm")
        try folder.file("Cloud/a.txt", "möhüm")
        _ = try await library.receive(single)
        _ = try await library.addPlace(folder.url.appendingPathComponent("Cloud"))
        #expect(try await search("möhüm").hits.count == 2)
        for name in ["Mail/b.txt", "Cloud"] {
            try FileManager.default.removeItem(at: folder.url.appendingPathComponent(name))
        }
        #expect(try await search("möhüm").hits.isEmpty)
        #expect(try library.indexer.index.textSize() == 0)
    }

    // MARK: Reading

    /// Cannot be read at first, like a file in a cloud without a connection.
    private final class LateSource: TextSource {
        let fileExtensions: Set<String> = ["txt"]
        private let attempts = Mutex(0)

        func text(of file: URL) throws -> FileText? {
            if attempts.withLock({ $0 += 1; return $0 }) == 1 { throw StorageError.noAccess(file.lastPathComponent) }
            return FileText("möhüm")
        }
    }

    @Test func triesAgainWhatCouldNotBeRead() async throws {
        let library = try await Self.open(folder, [LateSource()])
        try folder.file("Documents/a.txt")
        let first = try await search("möhüm", library)
        #expect(first.hits.isEmpty)
        #expect(first.unread == 1)
        let second = try await search("möhüm", library)
        #expect(second.hits.count == 1)
        #expect(second.unread == 0)
    }

    /// With an update OmniDocs can learn to read more formats.
    @Test func readsKnownFilesWhenItCanReadMore() async throws {
        try folder.file("Documents/a.txt", "möhüm")
        let old = try await Self.open(folder, [])
        #expect(try await search("möhüm", old).hits.isEmpty)
        #expect(try await search("möhüm").hits.count == 1)
    }

    @Test func aCancelledSearchLeavesNoListener() async throws {
        for number in 0..<30 { try folder.file("Documents/\(number).txt", "möhüm") }
        let task = Task { try await search("möhüm") }
        task.cancel()
        _ = await task.result
        for _ in 0..<100 where library.changes.listeners.withLock({ !$0.isEmpty }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(library.changes.listeners.withLock(\.isEmpty))
    }

    // MARK: Limits

    @Test func stopsBeforeTheIndexGetsTooLarge() async throws {
        for number in 0..<30 { try folder.file("Documents/\(number).txt", "möhüm") }
        let index = library.indexer.index
        let indexer = SearchIndexer(
            index: index, locations: library.locations, sources: [PlainTextSource()], maximumText: 10
        )
        try await indexer.update(nil) {}
        // It looks after every 20 files.
        #expect(try index.textSize() == 20 * "möhüm".utf8.count)
        #expect(try index.gaps(in: nil).unread == 10)
        #expect(try index.matches(SearchQuery("29"), in: nil, limit: 10).count == 1)
        // With more room the others follow.
        let results = try await search("möhüm")
        #expect(results.hits.count == 30)
        #expect(results.unread == 0)
    }

    // MARK: Damage

    @Test func aDamagedIndexIsReplaced() async throws {
        let folder = try TemporaryFolder()
        try folder.file("Support/Search/index.sqlite", String(repeating: "no database ", count: 1_000))
        try folder.file("Documents/a.txt", "möhüm")
        let library = try await Self.open(folder)
        #expect(try await search("möhüm", library).hits.count == 1)
    }

    /// A full disk must not keep the user away from the files.
    @Test func worksWithoutAPlaceOnTheDisk() throws {
        let index = SearchIndex(in: URL(fileURLWithPath: "/dev/null"))
        let entry = FolderEntry(name: "보고서.txt", isFolder: false)
        try index.compare(FilePath(), with: Scan(files: [path("보고서.txt"): entry])) { _ in 1 }
        #expect(try index.matches(SearchQuery("보고"), in: nil, limit: 10).map(\.path) == [path("보고서.txt")])
        #expect(try index.waiting(in: nil, limit: 10).count == 1)
    }
}
