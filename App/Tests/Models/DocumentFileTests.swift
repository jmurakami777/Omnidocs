import Foundation
@testable import OmniDocs
import StorageCore
import Testing

/// Saving, for all documents that are written as a whole.
@MainActor
struct DocumentFileTests {
    /// A document that is only one text.
    @MainActor
    private final class Note: DocumentSource {
        var text = "" {
            didSet { file?.noteChange() }
        }
        /// What was typed, but is not told yet.
        var draft: String?
        var pause = Duration.zero
        weak var file: DocumentFile?

        func catchUp() async {
            if let draft { (self.draft, text) = (nil, draft) }
        }

        func writer() -> DocumentFile.Writer? {
            let text = text, pause = pause
            return { target in
                try await Task.sleep(for: pause)
                try text.write(to: target, atomically: true, encoding: .utf8)
            }
        }
    }

    private let storage: TestLibrary
    private let note = Note()

    init() async throws {
        storage = try await TestLibrary()
    }

    /// The file is open, and nothing has been changed yet.
    private func open(_ name: String = "a.txt", _ content: String = "a") async throws -> DocumentFile {
        try storage.file(name, content)
        let path = FilePath(.workspace, string: name)
        let file = DocumentFile(
            path: path, folder: path.parent ?? FilePath(), library: storage.library, jobs: JobCenter(),
            questions: Prompt(pause: .zero)
        )
        file.source = note
        let copy = try await file.makeCopy()
        // The file exists only as long as somebody holds the copy.
        note.text = try withExtendedLifetime(copy) { try String(contentsOf: copy.file(), encoding: .utf8) }
        note.file = file
        return file
    }

    @Test func savesWhatHasChanged() async throws {
        let file = try await open()
        #expect(!file.hasUnsavedChanges)
        note.text = "Üýtgedildi"
        #expect(file.hasUnsavedChanges)
        #expect(try storage.text("a.txt") == "a")
        try await file.save()
        #expect(!file.hasUnsavedChanges)
        #expect(try storage.text("a.txt") == "Üýtgedildi")
        #expect(file.questions.question == nil)
    }

    /// The last letters may still be on their way.
    @Test func asksForTheLatestVersion() async throws {
        let file = try await open()
        note.draft = "ab"
        #expect(!file.hasUnsavedChanges)
        #expect(await file.close())
        #expect(try storage.text("a.txt") == "ab")

        // In the background nobody answers any more.
        (note.text, note.draft) = ("abc", "abcd")
        await file.saveQuietly(catchesUp: false)
        #expect(try storage.text("a.txt") == "abc")
    }

    @Test func leavesAnUnchangedFileAlone() async throws {
        let file = try await open()
        try storage.file("a.txt", "by another app")
        try await file.save()
        #expect(await file.close())
        #expect(try storage.text("a.txt") == "by another app")
    }

    @Test func savesOneAfterTheOther() async throws {
        let file = try await open()
        note.pause = .milliseconds(200)
        note.text = "1"
        let first = Task { try await file.save() }
        #expect(await eventually { file.isSaving })
        note.text = "2"
        #expect(file.hasUnsavedChanges)
        try await file.save()
        try await first.value
        #expect(try storage.text("a.txt") == "2")
        #expect(!file.hasUnsavedChanges && !file.isSaving)
    }

    /// What is written while the file is being saved belongs to the next version.
    @Test func noticesChangesWhileItSaves() async throws {
        let file = try await open()
        note.pause = .milliseconds(200)
        note.text = "1"
        let saving = Task { try await file.save() }
        #expect(await eventually { file.isSaving && !file.jobs.jobs.isEmpty })
        note.text = "2"
        try await saving.value
        #expect(try storage.text("a.txt") == "1")
        #expect(file.hasUnsavedChanges)
    }

    @Test func closingWaitsForWhatIsWrittenLast() async throws {
        let file = try await open()
        note.pause = .milliseconds(200)
        note.text = "1"
        let closing = Task { await file.close() }
        #expect(await eventually { file.isSaving && !file.jobs.jobs.isEmpty })
        note.draft = "2"
        #expect(await closing.value)
        #expect(try storage.text("a.txt") == "2" && !file.hasUnsavedChanges)
    }

    /// Otherwise the new version could end up in the old file.
    @Test func copiesOnlyAfterSaving() async throws {
        let file = try await open()
        note.pause = .milliseconds(200)
        note.text = "1"
        let saving = Task { try await file.save() }
        #expect(await eventually { file.isSaving && !file.jobs.jobs.isEmpty })
        note.text = "2"
        try await file.saveCopy()
        try await saving.value
        #expect(try storage.text("a.txt") == "1")
        #expect(try storage.text("a 2.txt") == "2" && file.name == "a 2.txt" && !file.hasUnsavedChanges)
    }

    @Test func savesACopy() async throws {
        let file = try await open("Şertnamalar/a.txt")
        note.text = "1"
        try await file.saveCopy()
        #expect(file.path == FilePath(.workspace, string: "Şertnamalar/a 2.txt"))
        #expect(file.name == "a 2.txt")
        #expect(!file.hasUnsavedChanges)
        #expect(file.notice?.contains("a 2.txt") == true)
        note.text = "2"
        try await file.save()
        #expect(try storage.text("Şertnamalar/a.txt") == "a")
        #expect(try storage.text("Şertnamalar/a 2.txt") == "2")
        #expect(try await storage.library.items(in: .recents).map(\.name) == ["a 2.txt"])
    }

    @Test func sharesWhatIsOnTheScreen() async throws {
        let file = try await open()
        note.text = "1"
        let copy = try await file.share()
        #expect(try String(contentsOf: copy.file(), encoding: .utf8) == "1")
        #expect(try copy.file().lastPathComponent == "a.txt")
        #expect(try storage.text("a.txt") == "a")
    }

    /// Nobody may lose what another app has saved in the meantime.
    @Test func noticesOtherApps() async throws {
        let file = try await open()
        note.text = "1"
        try storage.file("a.txt", "by another app")
        await file.saveQuietly()
        #expect(file.problem == nil && file.hasUnsavedChanges)

        let stayed = file.questions.answer(with: [nil])
        #expect(await !file.close())
        #expect(await stayed.value == [.savedElsewhere])
        let copied = file.questions.answer(with: [.copy])
        #expect(await file.close())
        _ = await copied.value
        #expect(try storage.text("a.txt") == "by another app")
        #expect(try storage.text("a 2.txt") == "1")
    }

    @Test func replacesTheVersionOfAnotherAppWhenTheUserWantsIt() async throws {
        let file = try await open()
        note.text = "1"
        try storage.file("a.txt", "by another app")
        let replaced = file.questions.answer(with: [.goOn])
        #expect(await file.close())
        _ = await replaced.value
        #expect(try storage.text("a.txt") == "1")
    }

    @Test func tellsWhenSavingFails() async throws {
        let file = try await open()
        note.text = "1"
        try FileManager.default.removeItem(at: storage.folder.url.appendingPathComponent("Documents/a.txt"))
        await file.saveQuietly()
        #expect(file.problem?.hasPrefix("Your last changes are not saved yet.") == true)

        let reason = StorageError.notFound("a.txt").localizedDescription
        let answered = file.questions.answer(with: [.tryAgain, .copy])
        #expect(await file.close())
        #expect(await answered.value == [.cannotSave(reason), .cannotSave(reason)])
        #expect(try storage.text("a.txt") == "1")
    }

    @Test func givesUpOnlyWhenTheUserWantsIt() async throws {
        let file = try await open()
        note.text = "1"
        try storage.file("a.txt", "by another app")
        let answered = file.questions.answer(with: [.giveUp])
        #expect(await file.close())
        _ = await answered.value
        #expect(try storage.text("a.txt") == "by another app")
    }

    @Test func aDocumentThatNeverOpenedCanBeClosed() async throws {
        let file = DocumentFile(
            path: FilePath(.workspace, string: "gone.txt"), folder: FilePath(), library: storage.library,
            jobs: JobCenter(), questions: Prompt(pause: .zero)
        )
        await #expect(throws: StorageError.notFound("gone.txt")) { try await file.makeCopy() }
        #expect(await file.close())
        await #expect(throws: CancellationError.self) { try await file.share() }
    }
}
