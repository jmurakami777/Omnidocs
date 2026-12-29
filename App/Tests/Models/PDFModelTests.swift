import ArchiveEngine
import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

@MainActor
struct PDFModelTests {
    private let storage: TestLibrary

    init() async throws {
        storage = try await TestLibrary()
    }

    private func model(_ name: String, _ content: String? = nil) throws -> PDFModel {
        if let content { try storage.file(name, content) }
        return PDFModel(
            path: FilePath(.workspace, string: name), library: storage.library, tools: TestPDF(),
            search: PDFSearch(pause: .zero)
        )
    }

    private static func pages(_ count: Int, _ text: String = "") -> String {
        (1...count).map { "\(text) \($0)" }.joined(separator: "\u{0C}")
    }

    // MARK: Opening

    @Test func opensAFile() async throws {
        let model = try model("Şertnama.pdf", Self.pages(3))
        #expect(model.phase == .opening)
        await model.open()
        #expect(model.phase == .ready)
        #expect(model.info.pageCount == 3)
        #expect(model.name == "Şertnama.pdf")

        // The screen does not notice when another app changes the file.
        let source = try #require(model.source)
        try storage.file("Şertnama.pdf", "changed")
        #expect(try String(contentsOf: source, encoding: .utf8) == Self.pages(3))
    }

    @Test func asksForThePassword() async throws {
        let model = try model("a.pdf", "пароль|" + Self.pages(2))
        await model.open()
        #expect(model.phase == .locked(isWrong: false))
        await model.unlock(with: "wrong")
        #expect(model.phase == .locked(isWrong: true))
        await model.unlock(with: "пароль")
        #expect(model.phase == .ready)
        #expect(model.password == "пароль")
        #expect(model.info.pageCount == 2)
    }

    @Test func explainsWhatDoesNotOpen() async throws {
        let damaged = try model("a.pdf", "")
        await damaged.open()
        #expect(damaged.phase == .failed(PDFError.damaged.localizedDescription))

        let missing = try model("missing.pdf")
        await missing.open()
        #expect(missing.phase == .failed(StorageError.notFound("missing.pdf").localizedDescription))
        // The user has brought the file back.
        try storage.file("missing.pdf", "page")
        await missing.open()
        #expect(missing.phase == .ready)
    }

    @Test func theHubOpensIt() async throws {
        try storage.file("a.pdf", "page")
        let hub = HubModel(library: storage.library, tools: Archiver(), pdf: TestPDF(), jobs: JobCenter())
        await hub.open(try await storage.item("a.pdf"))
        let document = try #require(hub.document)
        #expect(document.path == FilePath(.workspace, string: "a.pdf"))
        #expect(try await storage.library.items(in: .recents).count == 1)
        await hub.open(try await storage.item("a.pdf"))
        #expect(hub.document === document)
        #expect(hub.preview == nil)
    }

    // MARK: Moving around

    @Test func goesToPages() async throws {
        let model = try model("a.pdf", Self.pages(5))
        await model.open()
        model.go(to: 3)
        #expect(model.page == 3)
        let jump = model.jump
        model.go(to: 3)
        #expect(model.jump != jump)
        model.go(to: 5)
        model.go(to: -1)
        #expect(model.page == 3)
        #expect(model.go(toPageNamed: "2"))
        #expect(model.page == 1)
        #expect(!model.go(toPageNamed: "6"))
    }

    @Test func opensWhereTheUserStopped() async throws {
        let first = try model("a.pdf", Self.pages(5))
        await first.open()
        first.page = 4
        await first.toggleBookmark()
        first.go(to: 1)
        await first.toggleBookmark()
        await first.rename(first.bookmarks[1], to: " 결론 ")
        await first.rename(first.bookmarks[0], to: "  ")
        first.page = 2
        try await first.remember()

        let second = try model("a.pdf")
        await second.open()
        #expect(second.page == 2)
        #expect(second.jump.page == 2)
        #expect(second.bookmarks.map(\.title) == ["Page 2", "결론"])
        #expect(!second.hasBookmark)
        second.go(to: 4)
        #expect(second.hasBookmark)
        await second.toggleBookmark()
        await second.remove(second.bookmarks[0])
        #expect(second.bookmarks.isEmpty)

        // The file has become shorter in the meantime.
        try storage.file("a.pdf", Self.pages(2))
        let third = try model("a.pdf")
        await third.open()
        #expect(third.page == 1)
        #expect(third.problem == nil)
    }

    // MARK: Search

    @Test func findsWords() async throws {
        let model = try model("a.pdf", ["Договор", "x", "договор, ДОГОВОР", "제3조"].joined(separator: "\u{0C}"))
        await model.open()
        model.go(to: 1)
        model.search.text = "договор"
        await model.find()
        #expect(model.search.hits.map(\.page) == [0, 2, 2])
        #expect(model.search.position == 1)
        #expect(!model.search.isRunning)
        model.search.move(by: 1)
        model.search.move(by: 1)
        #expect(model.search.position == 0)
        model.search.move(by: -1)
        #expect(model.search.position == 2)
        model.search.show(model.search.hits[1])
        #expect(model.search.position == 1)

        // Nothing further down, so it starts again at the top.
        model.go(to: 3)
        await model.find()
        #expect(model.search.position == 0)

        model.search.text = "нет такого"
        await model.find()
        #expect(model.search.hasFoundNothing)
        #expect(model.search.current == nil)
        model.search.move(by: 1)
        model.search.text = " "
        await model.find()
        #expect(!model.search.hasFoundNothing)
        #expect(!model.search.isRunning)
    }

    @Test func stopsAtTooManyResults() async throws {
        let model = try model("a.pdf", Self.pages(60, String(repeating: "a", count: 9)))
        await model.open()
        model.search.text = "a"
        await model.find()
        #expect(model.search.hits.count == PDFSearch.limit)
        #expect(model.search.hasMore)
    }

    @Test func aNewSearchEndsTheOldOne() async throws {
        let model = try model("a.pdf", Self.pages(3, "abc"))
        await model.open()
        model.search.text = "a"
        let first = Task { await model.find() }
        first.cancel()
        await first.value
        #expect(model.search.hits.isEmpty)
        model.search.text = "c"
        await model.find()
        #expect(model.search.hits.count == 3)
    }

    // MARK: Preferences

    @Test func remembersHowTheUserReads() throws {
        let name = "PDFModelTests \(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }
        let first = PDFPreferences(store: store)
        #expect(first.layout == .continuous)
        #expect(first.paper == .original)
        first.layout = .twoPages
        first.paper = .followsSystem
        let second = PDFPreferences(store: store)
        #expect(second.layout == .twoPages)
        #expect(second.paper == .followsSystem)

        #expect(!PDFPreferences.Paper.original.isInverted(inDarkMode: true))
        #expect(PDFPreferences.Paper.followsSystem.isInverted(inDarkMode: true))
        #expect(!PDFPreferences.Paper.followsSystem.isInverted(inDarkMode: false))
        #expect(PDFPreferences.Paper.dark.isInverted(inDarkMode: false))
        let titles = PDFPreferences.Paper.allCases.map(\.title) + PDFPreferences.Layout.allCases.map(\.title)
        #expect(Set(titles).count == 6)
    }
}
