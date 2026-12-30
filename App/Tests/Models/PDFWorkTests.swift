import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

/// Work on whole files.
@MainActor
struct PDFWorkTests {
    private let storage: TestLibrary

    init() async throws {
        storage = try await TestLibrary()
    }

    // MARK: Forms

    @Test func makesAnswersPermanent() async throws {
        let model = try await storage.document("{name=Aman}")
        let editor = try await model.prepare(for: .filling)
        editor.fill(try #require(editor.contents.form.fields.first), with: .text("Оля"))
        try await model.note("x")
        try await model.flatten(.fields)
        #expect(try model.pages == ["Оля *x"])
        #expect(try await model.prepare(for: .filling).contents.form.fields.isEmpty)
        model.undo()
        #expect(model.stage?.changes.values == ["name": .text("Оля")])
    }

    // MARK: Text recognition

    @Test func recognizesText() async throws {
        let model = try await storage.document("a\u{0C} \u{0C}")
        try await model.note("x", on: 1)
        try await model.recognizeText(in: ["ko-KR"])
        #expect(try model.pages == ["a", "  *x scan ko-KR", ""])
        #expect(model.notice?.hasPrefix("1 of 2 pages without text can be searched now.") == true)
        model.search.text = "scan"
        await model.find()
        #expect(model.search.hits.map(\.page) == [1])
        #expect(PDFRecognition(scanned: 1, readable: 1).message.hasPrefix("The page without text can be"))
    }

    @Test func saysWhenThereIsNothingToRecognize() async throws {
        let text = try await storage.document("a")
        await text.attempt { try await text.recognizeText(in: []) }
        #expect(text.problem == PDFWorkProblem.everyPageHasText.localizedDescription)
        let empty = try await storage.document("a\u{0C}", name: "b.pdf")
        await empty.attempt { try await empty.recognizeText(in: []) }
        #expect(empty.problem == PDFWorkProblem.noTextFound.localizedDescription)
        #expect(empty.stages.count == 1 && !empty.isBusy)
    }

    // MARK: Blacking out

    @Test func blacksOut() async throws {
        let model = try await storage.document("Aman [Öwezow] came\u{0C}<title Aman Öwezow>[Öwezow] again")
        #expect(try await model.blackOut(removesDetails: true).isEmpty)
        #expect(model.stages.count == 1, "Nothing was marked")
        try await model.note("x")
        try await model.cover(0)

        let left = try await model.blackOut(removesDetails: false)
        #expect(try model.pages == ["picture Aman came *x", "<title Aman Öwezow>[Öwezow] again"])
        #expect(left == [
            PDFLeftover(word: "Öwezow", pages: [1], places: ["the information about the document"]),
        ])
        #expect(try await model.prepare(for: .editing).changes.covers.isEmpty)
        #expect(model.hasUnsavedChanges)

        model.undo()
        #expect(model.stage?.changes.covers.count == 1)
        try await model.cover(1)
        #expect(try await model.blackOut(removesDetails: true).isEmpty)
        #expect(try model.pages == ["picture Aman came *x", "picture again"])
    }

    @Test func savesWhatIsBlackedOut() async throws {
        let model = try await storage.document("Aman [Öwezow] came")
        try await model.cover(0)
        #expect(try await model.blackOut(inCopy: true, removesDetails: true).isEmpty)
        #expect(model.name == "a 2.pdf" && !model.hasUnsavedChanges)
        #expect(try storage.text("a.pdf") == "Aman [Öwezow] came", "Only the copy is without the word")
        #expect(try storage.text("a 2.pdf") == "picture Aman came")
        #expect(model.notice?.hasSuffix("The marked areas are black, and what was under them is gone.") == true)

        let other = try await storage.document("[Öwezow] came\u{0C}Öwezow again", name: "b.pdf")
        try await other.cover(0)
        #expect(try await other.blackOut(inCopy: false, removesDetails: true).map(\.pages) == [[1]])
        #expect(try storage.text("b.pdf") == "picture came\u{0C}Öwezow again")
        #expect(other.notice == nil, "The list of the other places says more")
    }

    /// Saving the copy can fail or be stopped, and iOS can ask for the changes in between.
    @Test func neverBlacksOutTheFileInsteadOfTheCopy() async throws {
        let model = try await storage.document("Aman [Öwezow] came")
        try await model.cover(0)
        #expect(try await model.blackOut(isForCopy: true, removesDetails: true).isEmpty)
        await model.saveQuietly()
        #expect(model.isOnlyForCopy && model.hasUnsavedChanges && model.notice == nil)
        // What is made of it is only for the copy, too.
        try await model.arrange { $0.rotating([PDFPageID(0)], by: 90) }
        await model.saveQuietly()
        #expect(try storage.text("a.pdf") == "Aman [Öwezow] came")

        #expect(await model.close())
        #expect(!model.isOnlyForCopy && model.name == "a 2.pdf")
        #expect(try storage.text("a.pdf") == "Aman [Öwezow] came")
        #expect(try !storage.text("a 2.pdf").contains("Öwezow"))
        // Now it is an ordinary file.
        try await model.note("x")
        await model.saveQuietly()
        #expect(try storage.text("a 2.pdf").contains("*x"))
        #expect(try await storage.names() == ["a 2.pdf", "a.pdf"])
    }

    @Test func doesNotSayThatWordsAreGoneWhenTheyAreNot() async throws {
        let model = try await storage.document("Aman [Öwezow] came")
        try await model.cover(0)
        try FileManager.default.removeItem(at: storage.url("a.pdf"))
        #expect(try await model.blackOut(inCopy: false, removesDetails: true).isEmpty)
        #expect(model.notice == nil && model.problem != nil && model.hasUnsavedChanges)
    }

    /// The next version is made of what is there when the work begins.
    @Test func takesNoChangesWhileItWorks() async throws {
        let model = try await storage.document("a\u{0C}b", pause: .milliseconds(200))
        try await model.note("x")
        let editor = try await model.prepare(for: .editing)
        let work = Task { try await model.arrange { $0.deleting([PDFPageID(1)]) } }
        #expect(await eventually { model.isBusy })
        #expect(editor.isLocked)
        editor.answer(.note(PDFPageID(0), PDFPoint(x: 100, y: 100)), with: "late")
        // iOS can end the app at any time, so what is there already is saved meanwhile.
        await model.saveQuietly()
        #expect(try storage.text("a.pdf") == "a *x\u{0C}b")
        try await work.value
        #expect(!editor.isLocked)
        #expect(try model.pages == ["a *x"])
    }

    /// The areas stay marked when something else is done first.
    @Test func takesMarkedAreasAlong() async throws {
        let model = try await storage.document("a\u{0C}[b]\u{0C}[c]")
        try await model.cover(1)
        try await model.cover(2)
        try await model.arrange { $0.moving([PDFPageID(2)], to: 0).deleting([PDFPageID(0)]) }
        #expect(try model.pages == ["[c]", "[b]"])
        let covers = try await model.prepare(for: .editing).changes.covers
        #expect(Set(covers.keys) == [PDFPageID(0), PDFPageID(1)])
        #expect(try await model.blackOut(removesDetails: false).isEmpty)
        #expect(try model.pages == ["picture ", "picture "])
    }

    // MARK: Passwords

    @Test func protectsAFile() async throws {
        let model = try await storage.document("a")
        try await model.note("x")
        try await model.protect(with: PDFPasswords(opening: "açar"))
        #expect(model.stage?.password == "açar")
        #expect(try await model.prepare(for: .editing).changes.marks.isEmpty, "They are in the new version")
        #expect(model.stage?.protection?.isOwner == true)
        try await model.save()
        #expect(try storage.text("a.pdf") == "açar|a *x")

        try await model.protect(with: PDFPasswords(opening: "açar", changing: "ключ", permissions: .printing))
        #expect(model.stage?.password == "ключ")
        try await model.protect(with: nil)
        try await model.save()
        #expect(try storage.text("a.pdf") == "a *x")
    }

    @Test func onlyTheAuthorChangesPasswords() async throws {
        let model = try await storage.document("read>change|a", password: "read")
        let asked = model.questions.answer(with: [.password("change")])
        try await model.protect(with: nil)
        #expect(await asked.value == [.password(file: "a.pdf", isForChanges: true, isWrong: false)])
        #expect(model.stage?.protection == nil)
    }

    // MARK: New files

    @Test func makesFilesFromPages() async throws {
        let model = try await storage.document("a\u{0C}b\u{0C}c", name: "회의/Şertnama.pdf")
        try await model.note("x", on: 1)
        let changes = try #require(model.stage).changes, pages = changes.pages.map(\.id)
        try await model.extract([[pages[0], pages[2]], [pages[1]], [pages[1]]], from: PDFArrangement(changes))
        #expect(try await storage.names("회의") == [
            "Şertnama, page 2 2.pdf", "Şertnama, page 2.pdf", "Şertnama, pages 1, 3.pdf", "Şertnama.pdf",
        ])
        #expect(try storage.text("회의/Şertnama, pages 1, 3.pdf") == "a\u{0C}c")
        #expect(try storage.text("회의/Şertnama, page 2.pdf") == "b *x")
        #expect(model.notice == "3 new files are ready.")
        #expect(model.stages.count == 1)

        model.notice = nil
        try await model.extract([[pages[0]]], from: PDFArrangement(changes))
        #expect(model.notice == "\"Şertnama, page 1.pdf\" is ready.")
        try await model.extract([], from: PDFArrangement(changes))
        let many = stride(from: 0, to: 60, by: 2).map(\.self)
        #expect(PDFModel.title(for: many, of: "a.pdf") == "a, some pages.pdf")
    }
}
