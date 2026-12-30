import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

@MainActor
struct PDFSavingTests {
    private let storage: TestLibrary

    init() async throws {
        storage = try await TestLibrary()
    }

    @Test func savesWhatHasChanged() async throws {
        let model = try await storage.document("a\u{0C}b")
        #expect(!model.hasUnsavedChanges)
        try await model.note("x", on: 1)
        #expect(model.hasUnsavedChanges)
        #expect(try storage.text("a.pdf") == "a\u{0C}b")
        try await model.save()
        #expect(!model.hasUnsavedChanges)
        #expect(try storage.text("a.pdf") == "a\u{0C}b *x")

        // What was undone goes from the file, too.
        model.undo()
        #expect(model.hasUnsavedChanges)
        try await model.save()
        #expect(try storage.text("a.pdf") == "a\u{0C}b")
        try await model.arrange { $0.deleting([PDFPageID(0)]) }
        try await model.save()
        #expect(try storage.text("a.pdf") == "b")
        model.undo()
        try await model.save()
        #expect(try storage.text("a.pdf") == "a\u{0C}b")
        #expect(model.questions.question == nil)
    }

    @Test func savesOneAfterTheOther() async throws {
        let model = try await storage.document("a", pause: .milliseconds(200))
        try await model.note("x")
        let first = Task { try await model.save() }
        #expect(await eventually { model.saving != nil })
        try await model.note("y")
        try await model.save()
        try await first.value
        #expect(try storage.text("a.pdf") == "a *x *y")
        #expect(!model.hasUnsavedChanges && model.saving == nil)
    }

    @Test func savesACopy() async throws {
        let model = try await storage.document("a", name: "Şertnamalar/a.pdf")
        try await model.note("x")
        try await model.saveCopy()
        #expect(model.path == FilePath(.workspace, string: "Şertnamalar/a 2.pdf"))
        #expect(!model.hasUnsavedChanges)
        try await model.note("y")
        try await model.save()
        #expect(try storage.text("Şertnamalar/a.pdf") == "a")
        #expect(try storage.text("Şertnamalar/a 2.pdf") == "a *x *y")
        #expect(try await storage.library.items(in: .recents).map(\.name) == ["a 2.pdf"])
    }

    @Test func sharesTheShownVersion() async throws {
        let model = try await storage.document("a")
        try await model.note("x")
        let copy = try await model.share()
        #expect(try String(contentsOf: copy.file(), encoding: .utf8) == "a *x")
        #expect(try copy.file().lastPathComponent == "a.pdf")
        #expect(try storage.text("a.pdf") == "a")
    }

    // MARK: Closing

    @Test func savesBeforeItCloses() async throws {
        let model = try await storage.document("a")
        #expect(await model.close())
        try await model.note("x")
        #expect(await model.close())
        #expect(try storage.text("a.pdf") == "a *x")
    }

    /// Nobody may lose what another app has saved in the meantime.
    @Test func noticesOtherApps() async throws {
        let model = try await storage.document("a")
        try await model.note("x")
        try storage.file("a.pdf", "by another app")
        await model.saveQuietly()
        #expect(model.problem == nil && model.hasUnsavedChanges)

        let stayed = model.questions.answer(with: [nil])
        #expect(await !model.close())
        #expect(await stayed.value == [.savedElsewhere])
        let copied = model.questions.answer(with: [.copy])
        #expect(await model.close())
        _ = await copied.value
        #expect(try storage.text("a.pdf") == "by another app")
        #expect(try storage.text("a 2.pdf") == "a *x")

        let second = try await storage.document()
        try await second.note("y")
        try storage.file("a.pdf", "once more")
        let replaced = second.questions.answer(with: [.goOn])
        #expect(await second.close())
        _ = await replaced.value
        #expect(try storage.text("a.pdf") == "by another app *y")
    }

    @Test func tellsWhenSavingFails() async throws {
        let model = try await storage.document("a")
        try await model.note("x")
        try FileManager.default.removeItem(at: storage.folder.url.appendingPathComponent("Documents/a.pdf"))
        await model.saveQuietly()
        #expect(model.problem?.hasPrefix("Your last changes are not saved yet.") == true)

        let reason = StorageError.notFound("a.pdf").localizedDescription
        let answered = model.questions.answer(with: [.tryAgain, .copy])
        #expect(await model.close())
        #expect(await answered.value == [.cannotSave(reason), .cannotSave(reason)])
        #expect(try storage.text("a.pdf") == "a *x")
    }

    @Test func givesUpOnlyWhenTheUserWantsIt() async throws {
        let model = try await storage.document("a")
        try await model.note("x")
        try storage.file("a.pdf", "by another app")
        let answered = model.questions.answer(with: [.giveUp])
        #expect(await model.close())
        _ = await answered.value
        #expect(try storage.text("a.pdf") == "by another app")
    }

    /// Someone who has marked a name may believe that it is gone already.
    @Test func remindsOfMarkedAreas() async throws {
        let model = try await storage.document("a")
        try await model.cover(0)
        #expect(!model.hasUnsavedChanges)
        let stayed = model.questions.answer(with: [nil])
        #expect(await !model.close())
        #expect(await stayed.value == [.covers(1)])
        let closed = model.questions.answer(with: [.giveUp])
        #expect(await model.close())
        _ = await closed.value
        #expect(try storage.text("a.pdf") == "a")
    }
}
