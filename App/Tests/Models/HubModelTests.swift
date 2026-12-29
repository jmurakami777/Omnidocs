import ArchiveEngine
import Foundation
@testable import OmniDocs
import StorageCore
import Testing

@MainActor
struct HubModelTests {
    private let storage: TestLibrary
    private let hub: HubModel

    init() async throws {
        storage = try await TestLibrary()
        hub = HubModel(library: storage.library, tools: Archiver(), pdf: TestPDF(), jobs: JobCenter())
    }

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    private func names(_ folder: String = "") async throws -> [String] {
        try await storage.library.items(in: path(folder)).map(\.name).sorted()
    }

    // MARK: Navigation

    @Test func aNewWindowKnowsTheWayBack() {
        let hub = HubModel(
            library: storage.library, tools: Archiver(), pdf: TestPDF(), jobs: JobCenter(), start: path("a/b")
        )
        #expect(hub.section == .files)
        #expect(hub.path == [.folder(path("a")), .folder(path("a/b"))])

        hub.section = .trash
        #expect(hub.path.isEmpty)
    }

    @Test func opensFoldersAndFiles() async throws {
        try storage.file("x/a.txt", "1")
        await hub.open(try await storage.item("x"))
        #expect(hub.path == [.folder(path("x"))])

        await hub.open(try await storage.item("x/a.txt"))
        #expect(hub.preview?.lastPathComponent == "a.txt")
        #expect(try await storage.library.items(in: .recents).map(\.path) == [path("x/a.txt")])
        #expect(hub.problem == nil)
    }

    /// A large file from an archive or from the cloud can take a while.
    @Test func showsOnlyWhatTheUserStillWaitsFor() async throws {
        let log = Log()
        func tap(_ name: String) -> Task<Void, Never> {
            Task {
                await hub.open(name) {
                    log.started.append(name)
                    try await Task.sleep(for: .milliseconds(300))
                    return name
                } show: {
                    log.shown.append($0)
                }
            }
        }
        // Two taps on the same file.
        for task in [tap("a"), tap("a")] { await task.value }
        #expect(log.started == ["a"])
        #expect(log.shown == ["a"])
        // Then the user prefers another one.
        for task in [tap("b"), tap("c")] { await task.value }
        #expect(log.shown == ["a", "c"])
        // Then the user goes somewhere else.
        let last = tap("d")
        #expect(await eventually { log.started.last == "d" })
        hub.section = .trash
        hub.path = [.folder(path("x"))]
        await last.value
        #expect(log.shown == ["a", "c"])
        #expect(hub.problem == nil)
    }

    @MainActor
    private final class Log {
        var started: [String] = []
        var shown: [String] = []
    }

    @Test func aDoubleTapOpensOneScreen() async throws {
        try storage.file("x/a.zip")
        let folder = try await storage.item("x"), archive = try await storage.item("x/a.zip")
        for item in [folder, folder, archive, archive] { await hub.open(item) }
        #expect(hub.path.count == 2)
    }

    @Test func opensFilesFromOtherApps() async throws {
        await hub.receive(try storage.folder.file("Mail/보고서.txt", "1"))
        #expect(hub.preview?.lastPathComponent == "보고서.txt")
        #expect(try await storage.library.places().count == 1)
        #expect(hub.folders.isEmpty)
    }

    @Test func aSingleFileFromOutsideKeepsItsName() async throws {
        let following = Task { await hub.follow() }
        defer { following.cancel() }
        try storage.file("a.txt")
        await hub.receive(try storage.folder.file("Mail/b.txt"))
        #expect(await eventually { hub.places.count == 1 })
        let recent = try #require(try await storage.library.items(in: .recents).first)
        #expect(!hub.isInOpenFolder(recent.path))
        #expect(hub.isInOpenFolder(path("a.txt")))
    }

    @Test func everyScreenHasATitle() async throws {
        let following = Task { await hub.follow() }
        defer { following.cancel() }
        let tag = try #require(await hub.createTag(named: "Möhüm", color: .red))
        await hub.addPlace(try storage.folder.folder("Şertnamalar"))
        #expect(await eventually { hub.tags.count == 1 && hub.places.count == 1 })
        let place = try #require(hub.places.first)

        let titles: [(HubLocation, String)] = [
            (.files, "Files"), (.folder(path("x/문서")), "문서"), (.folder(place.path), "Şertnamalar"),
            (.collection(.recents), "Recents"), (.collection(.favourites), "Favourites"),
            (.collection(.tag(tag.id)), "Möhüm"), (.trash, "Recently deleted"),
        ]
        for (location, title) in titles { #expect(hub.title(of: location) == title) }
    }

    @Test func leavesTheScreenOfADeletedTag() async throws {
        let following = Task { await hub.follow() }
        defer { following.cancel() }
        let tag = try #require(await hub.createTag(named: "Möhüm", color: .red))
        #expect(await eventually { hub.tags == [tag] })
        hub.section = .collection(.tag(tag.id))

        await hub.update(StorageCore.Tag(id: tag.id, name: "Möhüm", color: .blue))
        #expect(await eventually { hub.tags.first?.color == .blue })
        #expect(hub.section == .collection(.tag(tag.id)))

        await hub.delete(tag)
        #expect(await eventually { hub.section == .files })
    }

    @Test func addsAndRemovesAFolderFromOutside() async throws {
        let following = Task { await hub.follow() }
        defer { following.cancel() }
        await hub.addPlace(try storage.folder.folder("Cloud"))
        #expect(await eventually { hub.folders.map(\.name) == ["Cloud"] })
        let place = try #require(hub.folders.first)
        #expect(hub.section == .folder(place.path))

        await hub.removePlace(place)
        #expect(await eventually { hub.section == .files && hub.folders.isEmpty })

        // A folder of the app is only opened.
        await hub.addPlace(try storage.folder.folder("Documents/x/y"))
        #expect(hub.path == [.folder(path("x")), .folder(path("x/y"))])
        #expect(try await storage.library.places().isEmpty)
    }

    // MARK: Files

    @Test func changesFiles() async throws {
        try storage.file("a.docx", "1")
        await hub.createFolder(named: "x", in: FilePath())
        await hub.rename(try await storage.item("a.docx"), to: "Справка")
        await hub.duplicate([try await storage.item("Справка.docx")])
        #expect(try await names() == ["x", "Справка 2.docx", "Справка.docx"])

        await hub.move([path("Справка.docx")], to: path("x"))
        await hub.copy([path("x/Справка.docx"), path("Справка 2.docx")], to: path("x"))
        #expect(try await names("x") == ["Справка 2 2.docx", "Справка 2.docx", "Справка.docx"].sorted())

        await hub.moveToTrash([try await storage.item("x"), try await storage.item("Справка 2.docx")])
        #expect(try await names().isEmpty)
        await hub.add([try storage.folder.file("Mail/b.txt")], to: FilePath())
        #expect(try await names() == ["b.txt"])
        #expect(hub.problem == nil)
        #expect(hub.jobs.jobs.isEmpty)
    }

    @Test func marksFiles() async throws {
        try storage.file("a.txt")
        let tag = try #require(await hub.createTag(named: "x", color: .teal))
        await hub.setTag(tag, on: [try await storage.item("a.txt")], isOn: true)
        await hub.setFavourite(true, for: [try await storage.item("a.txt")])
        let item = try await storage.item("a.txt")
        #expect(item.tags == [tag])
        #expect(item.isFavourite)
        #expect(await hub.urls(for: [item]).map(\.lastPathComponent) == ["a.txt"])
    }

    @Test func saysWhatWentWrong() async throws {
        await hub.rename(FileItem(path: path("missing.txt"), kind: .text), to: "b")
        #expect(hub.problem?.message == StorageError.notFound("missing.txt").localizedDescription)

        hub.problem = nil
        hub.report(CancellationError())
        #expect(hub.problem == nil)
        #expect(await hub.urls(for: [FileItem(path: path("missing.txt"), kind: .text)]).isEmpty)
        #expect(hub.problem != nil)
    }

    // MARK: Trash

    @Test func restoresAndEmptiesTheTrash() async throws {
        for name in ["a.txt", "b.txt", "c.txt"] { try storage.file(name, "123") }
        try await storage.library.moveToTrash([path("a.txt"), path("b.txt"), path("c.txt")])
        let trash = TrashModel(library: storage.library, report: hub.report)
        await trash.load()
        #expect(trash.isLoaded)
        #expect(trash.totalSize == 9)

        await trash.restore([try #require(trash.items.first)])
        await trash.load()
        #expect(trash.items.count == 2)
        await trash.deleteForever(trash.items)
        await trash.load()
        #expect(trash.items.isEmpty)
        #expect(try await names().count == 1)
        #expect(hub.problem == nil)
    }

    // MARK: Preferences

    @Test func remembersHowFilesAreShown() throws {
        let name = "OmniDocsTests.\(UUID().uuidString)"
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }

        let preferences = HubPreferences(store: store)
        #expect(preferences.order == FileOrder(.name))
        #expect(!preferences.showsGrid)
        preferences.order = FileOrder(.size)
        preferences.showsGrid = true

        let again = HubPreferences(store: store)
        #expect(again.order == FileOrder(.size))
        #expect(again.showsGrid)
    }
}
