import ArchiveCore
import ArchiveEngine
import Foundation
@testable import OmniDocs
import StorageCore
import Testing

@MainActor
struct ArchiveModelTests {
    private let storage: TestLibrary
    private let hub: HubModel

    init() async throws {
        storage = try await TestLibrary()
        hub = HubModel(library: storage.library, tools: Archiver(), jobs: JobCenter())
    }

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    private func names(_ folder: String = "") async throws -> [String] {
        try await storage.library.items(in: path(folder)).map(\.name).sorted()
    }

    /// Creates an archive in the app's folder. The files in it are written for this only.
    private func makeArchive(
        _ name: String, _ files: [String: String], password: String? = nil
    ) async throws -> ArchiveModel {
        let source = storage.folder.url.appendingPathComponent("Source \(name)")
        for (file, text) in files { try storage.folder.file("Source \(name)/\(file)", text) }
        let items = try FileManager.default.contentsOfDirectory(atPath: source.path).sorted()
            .map { source.appendingPathComponent($0) }
        let url = try storage.folder.folder("Documents").appendingPathComponent(name)
        try await Archiver().pack(PackingList(items), into: url, level: .normal, password: password) { _ in }
        return hub.archive(path(name))
    }

    private func node(_ names: String..., in archive: ArchiveModel) throws -> ArchiveTree.Node {
        var node: ArchiveTree.Node?
        for name in names {
            node = try #require(archive.tree.children(of: node?.id).first { $0.name == name })
        }
        return try #require(node)
    }

    /// Types the passwords one after the other, as soon as there is a question. Nil closes the question.
    private func answer(_ passwords: String?...) -> Task<[PasswordQuestion], Never> {
        let prompt = hub.archives.password
        return Task {
            var questions: [PasswordQuestion] = []
            for password in passwords {
                guard await eventually({ prompt.question != nil }), let question = prompt.question else { break }
                questions.append(question)
                prompt.answer(password)
            }
            return questions
        }
    }

    // MARK: Looking inside

    @Test func opensFromTheFileList() async throws {
        _ = try await makeArchive("Şertnama.zip", ["문서/보고서.txt": "1", "readme.txt": "2"])
        await hub.open(try await storage.item("Şertnama.zip"))
        guard case .archive(let archive, nil) = hub.path.last else { return #expect(Bool(false), "no archive") }
        await archive.load()
        #expect(archive.state == .open)
        #expect(archive.tree.fileCount == 2)
        #expect(hub.title(of: hub.path[0]) == "Şertnama.zip")

        let folder = try node("문서", in: archive)
        await hub.open(folder, in: archive)
        #expect(hub.path.last == .archive(archive, folder: folder.id))
        #expect(hub.title(of: hub.path[1]) == "문서")
        #expect(try await storage.library.items(in: .recents).map(\.name) == ["Şertnama.zip"])
        // Nothing was extracted.
        #expect(try await names() == ["Şertnama.zip"])
    }

    @Test func showsAFileWithoutLeavingACopy() async throws {
        let archive = try await makeArchive("a.zip", ["x/보고서.txt": "Hello"])
        await archive.load()
        await hub.open(try node("x", "보고서.txt", in: archive), in: archive)
        let preview = try #require(hub.preview)
        #expect(preview.lastPathComponent == "보고서.txt")
        #expect(try String(contentsOf: preview, encoding: .utf8) == "Hello")

        hub.preview = nil
        #expect(await eventually { !FileManager.default.fileExists(atPath: preview.path) })
    }

    @Test func opensAnArchiveInsideAnArchive() async throws {
        _ = try await makeArchive("inner.zip", ["deep.txt": "1"])
        let inner = try Data(contentsOf: storage.folder.url.appendingPathComponent("Documents/inner.zip"))
        let source = try storage.folder.file("Source outer.zip/x/inner.zip")
        try inner.write(to: source)
        let outer = try await makeArchive("outer.zip", [:])
        await outer.load()
        await hub.open(try node("x", "inner.zip", in: outer), in: outer)

        guard case .archive(let archive, nil) = hub.path.last else { return #expect(Bool(false), "no archive") }
        await archive.load()
        #expect(archive.tree.children(of: nil).map(\.name) == ["deep.txt"])
        // It has no folder of its own, so the user has to choose one.
        #expect(hub.folder(of: archive) == nil)
        #expect(hub.folder(of: outer) == FilePath())
    }

    @Test func tellsWhyAFileCannotBeOpened() async throws {
        try storage.file("fake.zip", "This is only text.")
        let archive = hub.archive(path("fake.zip"))
        await archive.load()
        #expect(archive.state == .failed(ArchiveError.notAnArchive.localizedDescription))
        await hub.extract(try await storage.item("fake.zip"), to: FilePath())
        #expect(hub.problem?.message == ArchiveError.notAnArchive.localizedDescription)
    }

    // MARK: Extracting

    @Test func severalItemsGetAFolderOfTheirOwn() async throws {
        _ = try await makeArchive("보고서.zip", ["a.txt": "1", "b/c.txt": "2"])
        await hub.extract(try await storage.item("보고서.zip"), to: FilePath())
        #expect(try await names() == ["보고서", "보고서.zip"])
        #expect(try await names("보고서") == ["a.txt", "b"])
        #expect(hub.notice == HubModel.Notice(message: "\"보고서\" is ready", folder: FilePath()))
        // Again, without overwriting anything.
        await hub.extract(try await storage.item("보고서.zip"), to: FilePath())
        #expect(try await names() == ["보고서", "보고서 2", "보고서.zip"])
    }

    @Test func aSingleItemNeedsNoFolder() async throws {
        _ = try await makeArchive("x.zip", ["Folder/a.txt": "1", "Folder/b.txt": "2"])
        await hub.extract(try await storage.item("x.zip"), to: FilePath())
        #expect(try await names() == ["Folder", "x.zip"])
        #expect(try await names("Folder") == ["a.txt", "b.txt"])
    }

    /// The folders above the selection stay in the archive.
    @Test func extractsASelection() async throws {
        let archive = try await makeArchive("x.zip", ["a/b/1.txt": "1", "a/b/2.txt": "2", "a/b/c/3.txt": "3"])
        await archive.load()
        let target = try await storage.library.createFolder(named: "Target", in: FilePath())
        let nodes = [try node("a", "b", "1.txt", in: archive), try node("a", "b", "c", in: archive)]
        await hub.extract(nodes, from: archive, to: target)
        #expect(try await names("Target") == ["1.txt", "c"])
        #expect(try await names("Target/c") == ["3.txt"])
        #expect(hub.notice?.message == "2 items are ready")
    }

    @Test func asksBeforeLargeArchives() async throws {
        let archive = try await makeArchive("x.zip", ["a.txt": "1", "b.txt": "2"])
        var context = hub.archives
        context.limits = ArchiveLimits(files: 1)
        let url = try await storage.library.url(for: path("x.zip"))
        let limited = ArchiveModel(name: "x.zip", file: archive.file, context: context) { url }
        await limited.load()

        let no = Task {
            #expect(await eventually { context.warning.question == .manyFiles(2) })
            context.warning.answer(nil)
        }
        await #expect(throws: CancellationError.self) { try await limited.extract(nil, to: FilePath()) }
        await no.value
        #expect(try await names() == ["x.zip"])

        let yes = Task {
            #expect(await eventually { context.warning.question != nil })
            context.warning.answer(true)
        }
        #expect(try await limited.extract(nil, to: FilePath()) == [path("x")])
        await yes.value
    }

    // MARK: Passwords

    @Test func asksUntilThePasswordIsRight() async throws {
        let archive = try await makeArchive("x.zip", ["a.txt": "Hello"], password: "şäher")
        await archive.load()
        #expect(archive.state == .open)

        let answers = answer("wrong", "şäher")
        await hub.open(try node("a.txt", in: archive), in: archive)
        #expect(await answers.value == [
            PasswordQuestion(archive: "x.zip", isWrong: false), PasswordQuestion(archive: "x.zip", isWrong: true),
        ])
        #expect(hub.preview != nil)

        // From now on the archive knows the password.
        await hub.extract(nil, from: archive, to: FilePath())
        #expect(try await names() == ["a.txt", "x.zip"])
        #expect(hub.problem == nil)
    }

    @Test func givingUpLeavesNothingBehind() async throws {
        let archive = try await makeArchive("x.zip", ["a.txt": "Hello"], password: "right")
        await archive.load()
        let answers = answer("wrong", nil)
        await hub.extract(nil, from: archive, to: FilePath())
        #expect(await answers.value.count == 2)
        #expect(try await names() == ["x.zip"])
        #expect(hub.problem == nil)
        #expect(hub.notice == nil)
    }

    // MARK: Compressing

    @Test func createsAProtectedArchive() async throws {
        try storage.file("Maglumat/보고서.txt", "Hello")
        let item = try await storage.item("Maglumat")
        var draft = CompressionDraft(for: [item])
        #expect(draft.fileName == "Maglumat.zip")
        draft.isProtected = true
        draft.password = "secret"
        draft.repetition = "secret"
        #expect(draft.problem == nil)
        await hub.compress([item], draft)
        #expect(hub.problem == nil)
        #expect(hub.notice?.message == "\"Maglumat.zip\" is ready")

        let archive = hub.archive(path("Maglumat.zip"))
        await archive.load()
        #expect(try node("Maglumat", "보고서.txt", in: archive).isProtected)
        let answers = answer("secret")
        await hub.extract(nil, from: archive, to: FilePath())
        #expect(await answers.value.count == 1)
        #expect(try await names() == ["Maglumat", "Maglumat 2", "Maglumat.zip"])
    }

    @Test func tellsWhichLinksWereLeftOut() async throws {
        try storage.file("a/x.txt", "1")
        let documents = storage.folder.url.appendingPathComponent("Documents")
        try FileManager.default.createSymbolicLink(
            at: documents.appendingPathComponent("a/link"), withDestinationURL: documents
        )
        let item = try await storage.item("a")
        await hub.compress([item], CompressionDraft(for: [item]))
        #expect(hub.problem?.title == "Links were left out")
        #expect(hub.problem?.message.contains("a/link") == true)
        #expect(try await names() == ["a", "a.zip"])
    }

    @Test func checksTheDraft() async throws {
        try storage.file("report.docx")
        let item = try await storage.item("report.docx")
        var draft = CompressionDraft(for: [item])
        #expect(draft.fileName == "report.zip")
        #expect(CompressionDraft(for: [item, item]).fileName == "Archive.zip")
        #expect(draft.usedPassword == nil)

        draft.name = " "
        #expect(draft.problem == StorageError.invalidName.localizedDescription)
        draft.name = "x.ZIP"
        #expect(draft.fileName == "x.ZIP")
        #expect(draft.problem == nil)
        draft.isProtected = true
        #expect(draft.problem == "Enter a password.")
        draft.password = String(repeating: "가", count: 43)
        #expect(draft.problem == ArchiveError.passwordTooLong.localizedDescription)
        draft.password = "a"
        #expect(draft.problem == "The two passwords are different.")
        draft.repetition = "a"
        #expect(draft.problem == nil)
        #expect(draft.usedPassword == "a")
    }

    // MARK: List

    @Test func sortsFiltersAndSelects() async throws {
        let archive = try await makeArchive("x.zip", ["Annex 10.txt": "1", "Annex 2.txt": "22", "b/c.txt": "3"])
        await archive.load()
        let list = ArchiveFolderModel()
        #expect(list.isEmpty)
        list.show(archive.tree.children(of: nil))
        #expect(list.visibleLines.map(\.file.name) == ["b", "Annex 2.txt", "Annex 10.txt"])
        #expect(list.visibleLines.map(\.file.kind) == [.folder, .text, .text])
        list.order = FileOrder(.name, isAscending: false)
        #expect(list.visibleLines.map(\.file.name) == ["b", "Annex 10.txt", "Annex 2.txt"])

        list.text = "annex"
        list.startSelecting(list.visibleLines[0])
        #expect(list.selectedNodes.map(\.name) == ["Annex 10.txt"])
        list.toggleEverything()
        #expect(list.isEverythingSelected)
        list.toggle(list.visibleLines[1])
        #expect(list.selectedNodes.map(\.name) == ["Annex 10.txt"])
        list.toggleEverything()
        list.toggleEverything()
        #expect(list.selectedNodes.isEmpty)
        list.stopSelecting()
        #expect(!list.isSelecting)
    }
}
