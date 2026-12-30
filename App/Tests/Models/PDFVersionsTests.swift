import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

/// From one version of a file to the next, and back.
@MainActor
struct PDFVersionsTests {
    private let storage: TestLibrary

    init() async throws {
        storage = try await TestLibrary()
    }

    // MARK: Undo

    @Test func goesBackAndForth() async throws {
        let model = try await storage.document("a\u{0C}b\u{0C}c")
        #expect(!model.canUndo && !model.canRedo)
        try await model.note("x")
        model.go(to: 2)
        try await model.arrange { $0.rotating([PDFPageID(2)], by: 90).deleting([PDFPageID(1)]) }
        #expect(try model.pages == ["a *x", "c @90"])
        #expect(model.stages.count == 2 && model.info.pageCount == 2)
        #expect(model.page == 1, "Still the page that the user was reading")

        model.undo()
        #expect(model.stages.count == 1 && model.info.pageCount == 3)
        #expect(model.page == 2)
        #expect(model.stage?.changes.marks.map(\.text) == ["x"])
        model.undo()
        #expect(model.stage?.changes.marks.isEmpty == true)
        #expect(!model.canUndo && model.canRedo)

        model.redo()
        model.redo()
        #expect(try model.pages == ["a *x", "c @90"])
        #expect(!model.canRedo)

        model.undo()
        try await model.note("y")
        #expect(!model.canRedo, "After another change there is no way to the old version")
        model.redo()
        #expect(model.stages.count == 1)
    }

    @Test func keepsOnlyTheLastVersions() async throws {
        let model = try await storage.document("a")
        for _ in 1...8 { try await model.arrange { $0.rotating([PDFPageID(0)], by: 90) } }
        #expect(model.stages.count == PDFModel.mostStages)
        while model.canUndo { model.undo() }
        #expect(try model.pages == ["a @90 @90 @90"])
    }

    @Test func bringsBackTheFirstVersion() async throws {
        let model = try await storage.document("a\u{0C}b")
        #expect(!model.canRevert)
        await model.toggleBookmark()
        try await model.arrange { $0.deleting([PDFPageID(0)]) }
        try await model.save()
        #expect(model.bookmarks.isEmpty && model.canRevert)
        try await model.revert()
        #expect(!model.canRevert)
        #expect(try model.pages == ["a", "b"])
        #expect(model.bookmarks.map(\.title) == ["Page 1"])
        #expect(model.hasUnsavedChanges)
        try await model.save()
        #expect(try storage.text("a.pdf") == "a\u{0C}b")
        model.undo()
        #expect(try model.pages == ["b"])
    }

    // MARK: Bookmarks

    @Test func takesTheBookmarksAlong() async throws {
        let model = try await storage.document("a\u{0C}b\u{0C}c\u{0C}d")
        for page in 1...3 {
            model.go(to: page)
            await model.toggleBookmark()
        }
        await model.rename(model.bookmarks[1], to: "결론")
        try await model.arrange { $0.moving([PDFPageID(2)], to: 0).deleting([PDFPageID(3)]) }
        #expect(model.bookmarks.map(\.page) == [0, 2])
        #expect(model.bookmarks.map(\.title) == ["결론", "Page 3"])

        // Until the pages are saved like this, the file has its old numbers.
        try await model.remember()
        let before = try await storage.document()
        #expect(before.bookmarks.map(\.page) == [1, 2, 3])
        try await model.save()
        let after = try await storage.document()
        #expect(after.bookmarks.map(\.page) == [0, 2])
    }

    // MARK: What stands in the way

    @Test func asksForThePasswordForChanges() async throws {
        let model = try await storage.document("read>change|a\u{0C}b", password: "read")
        _ = try await model.prepare(for: .marking)
        _ = try await model.prepare(for: .filling)

        let closed = model.questions.answer(with: [nil])
        await #expect(throws: CancellationError.self) { try await model.prepare(for: .arranging) }
        #expect(await closed.value.count == 1)

        let asked = model.questions.answer(with: [.password("wrong"), .password("read"), .password("change")])
        try await model.arrange { $0.deleting([PDFPageID(0)]) }
        #expect(await asked.value == [false, true, true].map {
            .password(file: "a.pdf", isForChanges: true, isWrong: $0)
        })
        try await model.save()
        #expect(try storage.text("a.pdf") == "read>change|b", "The passwords stay")
    }

    @Test func asksBeforeSomethingBecomesPermanent() async throws {
        let model = try await storage.document("a")
        let refused = model.questions.answer(with: [nil])
        await #expect(throws: CancellationError.self) { try await model.confirm(.revert) }
        #expect(await refused.value == [.revert])
        let agreed = model.questions.answer(with: [.goOn])
        try await model.confirm(.flatten(.fields))
        #expect(await agreed.value == [.flatten(.fields)])
    }

    @Test func warnsAboutSignatures() async throws {
        let model = try await storage.document("a <signed>")
        let closed = model.questions.answer(with: [nil])
        await #expect(throws: CancellationError.self) { try await model.note("x") }
        #expect(await closed.value == [.signed])

        let answered = model.questions.answer(with: [.goOn])
        try await model.note("x")
        #expect(await answered.value == [.signed])
        // Asked and told only once.
        try await model.note("y")
        try await model.save()
        #expect(try storage.text("a.pdf") == "a  *x *y")
        #expect(model.notice == nil)
    }

    @Test func keepsTheSignedFile() async throws {
        let model = try await storage.document("a <signed>")
        let answered = model.questions.answer(with: [.copy])
        try await model.note("x")
        _ = await answered.value
        try await model.save()
        #expect(model.name == "a 2.pdf")
        #expect(model.notice == "You are now working in \"a 2.pdf\".")
        #expect(try storage.text("a.pdf") == "a <signed>")
        #expect(try storage.text("a 2.pdf") == "a  *x")
    }

    @Test func showsWhatCannotBeChanged() async throws {
        let model = try await storage.document("a <broken>")
        #expect(await model.attempt { try await model.prepare(for: .marking) } == nil)
        #expect(model.problem?.hasPrefix("This PDF can be read, but not changed.") == true)
        #expect(await model.close())
    }

    // MARK: One thing at a time

    @Test func waitsForTheNewVersion() async throws {
        let model = try await storage.document("a", pause: .milliseconds(300))
        let first = Task { try await model.arrange { $0.rotating([PDFPageID(0)], by: 90) } }
        #expect(await eventually { model.isBusy })
        await #expect(throws: CancellationError.self) {
            try await model.arrange { $0.rotating([PDFPageID(0)], by: 180) }
        }
        #expect(!model.canUndo)
        #expect(await !model.close())
        try await first.value
        #expect(try model.pages == ["a @90"])
        #expect(!model.isBusy && model.canUndo)
    }

    @Test func canBeStopped() async throws {
        let model = try await storage.document("a", pause: .seconds(60))
        let work = Task {
            await model.attempt { try await model.arrange { $0.rotating([PDFPageID(0)], by: 90) } } == nil
        }
        #expect(await eventually { !model.context.jobs.jobs.isEmpty })
        model.context.jobs.cancel(try #require(model.context.jobs.jobs.first).id)
        #expect(await work.value)
        #expect(model.stages.count == 1 && !model.isBusy)
        #expect(model.problem == nil)
    }
}
