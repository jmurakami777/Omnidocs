import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

/// What the file hub does with PDF files.
@MainActor
struct HubPDFTests {
    private let storage: TestLibrary
    private let hub: HubModel

    init() async throws {
        storage = try await TestLibrary()
        hub = try storage.hub()
    }

    private func items(_ names: String...) async throws -> [FileItem] {
        var items: [FileItem] = []
        for name in names { items.append(try await storage.item(name)) }
        return items
    }

    // MARK: Merging

    @Test func mergesFiles() async throws {
        try storage.file("x/a.pdf", "a <signed>")
        try storage.file("x/b.pdf", "geheim|b\u{0C}c")
        try storage.file("d.pdf", "d")
        var draft = try #require(PDFMergeDraft(try await items("x/a.pdf", "x/b.pdf", "d.pdf")))
        #expect(draft.fileName == "a and 2 more.pdf")
        draft.name = " Ähli resminamalar "
        let asked = hub.pdfQuestions.answer(with: [.password("geheim")])
        await hub.merge(draft)
        #expect(await asked.value == [.password(file: "b.pdf", isForChanges: false, isWrong: false)])
        #expect(try storage.text("x/Ähli resminamalar.pdf") == "a \u{0C}b\u{0C}c\u{0C}d")
        #expect(hub.notice == HubModel.Notice(
            message: "\"Ähli resminamalar.pdf\" is ready", folder: FilePath(.workspace, string: "x")
        ))
        #expect(hub.problem == HubModel.Problem(
            title: "Not everything was taken over", message: PDFLoss.signatures.message
        ))
        #expect(try storage.text("x/a.pdf") == "a <signed>", "The files stay as they were")
    }

    @Test func mergesNothingWithoutAPassword() async throws {
        try storage.file("a.pdf", "read>change|a")
        try storage.file("b.pdf", "b")
        let draft = try #require(PDFMergeDraft(try await items("a.pdf", "b.pdf")))
        let asked = hub.pdfQuestions.answer(with: [.password("read"), nil])
        await hub.merge(draft)
        #expect(await asked.value.last == .password(file: "a.pdf", isForChanges: true, isWrong: false))
        #expect(try await storage.names() == ["a.pdf", "b.pdf"])
        #expect(hub.problem == nil && hub.notice == nil)
    }

    @Test func checksWhatIsMerged() async throws {
        for name in ["a.pdf", "b.pdf", "c.txt"] { try storage.file(name, "1") }
        #expect(PDFMergeDraft([]) == nil)
        #expect(PDFMergeDraft(try await items("a.pdf")) == nil)
        #expect(PDFMergeDraft(try await items("a.pdf", "c.txt")) == nil)
        var draft = try #require(PDFMergeDraft(try await items("a.pdf", "b.pdf")))
        #expect(draft.problem == nil)
        draft.name = "a/b"
        #expect(draft.problem == StorageError.invalidName.localizedDescription)
        draft.name = " "
        #expect(draft.problem != nil)
        draft.name = "Б.PDF"
        #expect(draft.fileName == "Б.PDF")
    }

    // MARK: Files from other apps

    @Test func savesTheOpenDocumentFirst() async throws {
        try storage.file("a.pdf", "a")
        await hub.open(try await storage.item("a.pdf"))
        let first = try #require(hub.document?.pdf)
        await first.open()
        try await first.note("x")

        await hub.receive(try storage.folder.file("Cloud/b.pdf", "b"))
        let second = try #require(hub.document?.pdf)
        #expect(second !== first && second.name == "b.pdf")
        #expect(try storage.text("a.pdf") == "a *x")
        await hub.receive(try storage.folder.file("Cloud/b.pdf", "b"))
        #expect(hub.document?.pdf === second)
    }

    /// Closing the document would throw away the new order of the pages, or a text that is not on the page yet.
    @Test func doesNotThrowAwayWhatIsNotFinished() async throws {
        try storage.file("a.pdf", "a")
        await hub.open(try await storage.item("a.pdf"))
        let document = try #require(hub.document?.pdf)
        await document.open()
        document.hasOpenDraft = true
        await hub.receive(try storage.folder.file("Cloud/b.pdf", "b"))
        #expect(hub.document?.pdf === document && document.notice?.hasPrefix("Finish what you are doing") == true)
        #expect(try storage.text("b.pdf") == "b")

        document.hasOpenDraft = false
        let editor = try await document.prepare(for: .marking)
        editor.question = .text(PDFPageID(0), PDFPoint(x: 10, y: 10))
        #expect(await !document.close())
    }

    @Test func staysWhenTheUserWantsTo() async throws {
        try storage.file("a.pdf", "a")
        await hub.open(try await storage.item("a.pdf"))
        let document = try #require(hub.document?.pdf)
        await document.open()
        try await document.cover(0)
        let asked = document.questions.answer(with: [nil])
        await hub.receive(try storage.folder.file("Cloud/b.txt", "b"))
        #expect(await asked.value == [.covers(1)])
        #expect(hub.document?.pdf === document && hub.preview == nil)
    }
}
