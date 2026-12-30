import Foundation
@testable import OmniDocs
import StorageCore
import Testing

@MainActor
struct FolderModelTests {
    private let storage: TestLibrary

    init() async throws {
        storage = try await TestLibrary()
        for name in ["Annex 10.pdf", "Annex 2.pdf", "보고서.docx", "x/a.txt"] { try storage.file(name) }
    }

    private func model(_ source: FolderModel.Source = .folder(FilePath())) async -> FolderModel {
        let model = FolderModel(source: source, library: storage.library)
        await model.load()
        return model
    }

    private func names(_ model: FolderModel) -> [String] {
        model.visibleItems.map(\.name)
    }

    @Test func sortsAndFilters() async {
        let model = await model()
        #expect(names(model) == ["x", "Annex 2.pdf", "Annex 10.pdf", "보고서.docx"])
        model.order = model.order.selecting(.name)
        #expect(names(model) == ["x", "보고서.docx", "Annex 10.pdf", "Annex 2.pdf"])

        #expect(model.kinds == [.folder, .pdf, .word])
        model.filter.kinds = [.pdf]
        model.filter.text = "10"
        #expect(names(model) == ["Annex 10.pdf"])
        #expect(!model.isEmpty)
        #expect(model.kinds == [.folder, .pdf, .word])
    }

    @Test func recentFilesKeepTheirOrder() async throws {
        for name in ["Annex 2.pdf", "Annex 10.pdf"] {
            try await storage.library.markOpened(FilePath(.workspace, [name]))
        }
        let model = await model(.collection(.recents))
        #expect(names(model) == ["Annex 10.pdf", "Annex 2.pdf"])
        #expect(model.hasFixedOrder)
        #expect(model.folder == nil)
    }

    @Test func tellsAnEmptyFolderFromAMissingOne() async throws {
        let empty = try await storage.library.createFolder(named: "empty", in: FilePath())
        #expect(await model(.folder(empty)).isEmpty)

        let missing = await model(.folder(FilePath(.workspace, ["missing"])))
        #expect(!missing.isEmpty)
        #expect(missing.state == .failed(StorageError.notFound("missing").localizedDescription))
    }

    @Test func selects() async throws {
        let model = await model()
        model.startSelecting(model.visibleItems[1])
        #expect(model.selectedItems.map(\.name) == ["Annex 2.pdf"])
        model.toggle(model.visibleItems[2])
        model.toggle(model.visibleItems[1])
        #expect(model.selectedItems.map(\.name) == ["Annex 10.pdf"])
        #expect(!model.isEverythingSelected)

        model.toggleEverything()
        #expect(model.isEverythingSelected)
        try await storage.library.moveToTrash([FilePath(.workspace, ["x"])])
        await model.load()
        #expect(model.selection.count == 3)
        model.toggleEverything()
        #expect(model.selection.isEmpty)

        model.toggleEverything()
        model.stopSelecting()
        #expect(!model.isSelecting)
        #expect(model.selection.isEmpty)
    }

    /// Only files the user can see are touched.
    @Test func hiddenFilesAreNotPartOfTheSelection() async {
        let model = await model()
        model.toggleEverything()
        model.filter.kinds = [.word]
        #expect(model.selectedItems.map(\.name) == ["보고서.docx"])
    }

    /// Sorting them would hold up the screen for too long.
    @Test func sortsLongListsInTheBackground() async throws {
        for number in 0..<1_200 { try storage.file("many/\(number).txt") }
        let model = await model(.folder(FilePath(.workspace, ["many"])))
        #expect(await eventually { model.visibleItems.count == 1_200 })
        #expect(model.visibleItems.last?.name == "1199.txt")
        // Only the last word counts.
        model.filter.text = "119"
        model.filter.text = "1198"
        #expect(model.isArranging)
        #expect(await eventually { names(model) == ["1198.txt"] })
        #expect(!model.isArranging)
        #expect(names(model) == ["1198.txt"])
    }

    // MARK: Search

    @Test func findsFilesInOtherFoldersAndByTheirText() async throws {
        try storage.file("x/y/Möhüm.txt", "Birinji setir")
        try storage.file("z/Annex 7.txt", "MÖHÜM maglumat")
        let model = await model()
        model.filter.text = "mohum"
        #expect(model.isSearching)
        let searching = Task { await model.search() }
        #expect(await eventually { model.results?.isComplete == true })
        #expect(names(model).isEmpty)
        #expect(model.found.map(\.item.name) == ["Möhüm.txt", "Annex 7.txt"])
        #expect(model.found.map { $0.excerpt?.text } == [nil, "MÖHÜM maglumat"])
        #expect(!model.hasFoundNothing)

        // Files that are in the list already are not listed twice. The other filters count, too.
        model.filter.text = "annex"
        searching.cancel()
        let next = Task { await model.search() }
        defer { next.cancel() }
        #expect(await eventually { model.found.map(\.item.name) == ["Annex 7.txt"] })
        #expect(names(model) == ["Annex 2.pdf", "Annex 10.pdf"])
        model.filter.kinds = [.pdf]
        #expect(model.found.isEmpty)
        model.filter.kinds = []

        model.toggleEverything()
        #expect(model.selectedItems.count == 3)
        #expect(model.isEverythingSelected)
        await model.load()
        #expect(model.selection.count == 3)
    }

    @Test func searchesHereOrEverywhere() async throws {
        let model = await model(.folder(FilePath(.workspace, ["x"])))
        #expect(model.request == nil)
        model.filter.text = " "
        #expect(model.request == nil)
        model.filter.text = "보고"
        #expect(model.request?.folder == FilePath(.workspace, ["x"]))
        let here = Task { await model.search() }
        #expect(await eventually { model.hasFoundNothing })
        here.cancel()

        model.scope = .everywhere
        #expect(model.request == FolderModel.SearchRequest(text: "보고", folder: nil))
        let everywhere = Task { await model.search() }
        #expect(await eventually { model.found.map(\.item.name) == ["보고서.docx"] })
        everywhere.cancel()

        model.filter.text = ""
        await model.search()
        #expect(model.results == nil)
        #expect(model.found.isEmpty)
    }

    @Test func aCollectionIsOnlyFiltered() async {
        let model = await model(.collection(.favourites))
        model.filter.text = "a"
        #expect(!model.isSearching)
    }

    @Test func followsChanges() async throws {
        let model = FolderModel(source: .folder(FilePath()), library: storage.library)
        let following = Task { await model.follow() }
        defer { following.cancel() }
        #expect(await eventually { model.visibleItems.count == 4 })
        _ = try await storage.library.createFolder(named: "Türkmençe", in: FilePath())
        #expect(await eventually { names(model).contains("Türkmençe") })
    }
}
