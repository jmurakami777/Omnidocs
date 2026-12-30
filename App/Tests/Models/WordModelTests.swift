import Foundation
@testable import OmniDocs
import StorageCore
import Testing
import WordCore

@MainActor
struct WordModelTests {
    private let storage: TestLibrary
    private let page = TestWordPage()

    init() async throws {
        storage = try await TestLibrary()
    }

    private func open(_ name: String = "a.docx", comments: [WordComment] = []) async throws -> WordModel {
        try storage.word(name, "Şertnama", comments: comments)
        page.words = comments.map { WordCommentedWords(id: $0.id, text: "Şertnama") }
        let model = try storage.wordModel(name)
        await model.open(in: page)
        #expect(model.phase == .ready)
        return model
    }

    // MARK: Opening

    @Test func opensAFile() async throws {
        let model = try await open("Şertnamalar/Şertnama.docx")
        #expect(page.opened == [nil] && page.isPaper == false)
        #expect(model.word?.fonts.isEmpty == false)
        #expect(!model.file.hasUnsavedChanges && model.file.notice == nil)
        #expect(await model.file.close())
    }

    @Test func explainsWhyAFileDoesNotOpen() async throws {
        try storage.file("a.docx", "This is not a Word file.")
        let model = try storage.wordModel("a.docx")
        await model.open(in: page)
        guard case .failed(let reason) = model.phase else { Issue.record("It has opened"); return }
        #expect(!reason.isEmpty && page.opened.isEmpty)
        #expect(await model.file.close())
        // Somebody has put the right one there.
        try storage.word("a.docx", "Şertnama")
        await model.open(in: page)
        #expect(model.phase == .ready)
    }

    // MARK: Saving

    @Test func savesWhatThePageSends() async throws {
        let model = try await open()
        try page.write("Üýtgedildi")
        #expect(model.file.hasUnsavedChanges)
        try await model.file.save()
        #expect(!model.file.hasUnsavedChanges)
        var saved = try storage.word("a.docx")
        #expect(try saved.shows("Şertnama") && saved.shows("Üýtgedildi"))

        // Every save starts from the file as it was opened, so nothing appears twice.
        try page.write("ikinji", isKnown: false)
        #expect(await model.file.close())
        saved = try storage.word("a.docx")
        let text = String(decoding: try saved.page(), as: UTF8.self)
        #expect(text.components(separatedBy: "Üýtgedildi").count == 2 && text.contains("ikinji"))
    }

    @Test func knowsThatNothingHasChanged() async throws {
        let model = try await open()
        let before = try Data(contentsOf: storage.folder.url.appendingPathComponent("Documents/a.docx"))
        try page.write("x")
        page.undo()
        await model.catchUp()
        try await model.file.save()
        #expect(try Data(contentsOf: storage.folder.url.appendingPathComponent("Documents/a.docx")) == before)
    }

    @Test func savesHeaders() async throws {
        let model = try await open()
        try page.write("body")
        let margin = try #require(model.word?.margins.first)
        #expect(model.word?.title(of: margin) == "Header")
        await model.show(.margin(margin.id))
        #expect(model.phase == .ready && model.story == .margin(margin.id))
        try page.write("Türkmenistan", isKnown: false)
        await model.show(.body)
        // The page gets back what it had sent.
        #expect(page.opened.map { $0 == nil } == [true, true, false])
        #expect(page.blocks.count == 2)
        try await model.file.save()
        let saved = try storage.word("a.docx")
        #expect(try saved.shows("body") && !saved.shows("Türkmenistan"))
        let header = try #require(saved.margins.first { $0.text == "Türkmenistan" })
        #expect(header.kind == margin.kind)
    }

    /// Somebody goes on writing while the header is fetched.
    @Test func losesNoWordsBetweenTwoTexts() async throws {
        let model = try await open()
        let margin = try #require(model.word?.margins.first)
        page.afterAnswer = { [page] in try page.write("soňky söz", isKnown: false) }
        // The page still tells about the old text. That must not become the header.
        page.whileOpening = { [page] in try page.write("gijä galan") }
        await model.show(.margin(margin.id))
        #expect(model.phase == .ready && model.story == .margin(margin.id))
        await model.addComment("x")
        #expect(page.commands.isEmpty && model.comments.isEmpty, "A header cannot have comments")
        try await model.file.save()
        let saved = try storage.word("a.docx")
        #expect(try saved.shows("soňky söz"))
        #expect(!saved.margins.contains { $0.text.contains("söz") || $0.text.contains("galan") })
    }

    /// The app saves by itself in the moment in which somebody goes to the header.
    @Test func putsNoWordsOfTheBodyIntoAHeader() async throws {
        let model = try await open(), margin = try #require(model.word?.margins.first)
        try page.write("gövre", isKnown: false)
        page.whileAnswering = { await model.show(.margin(margin.id)) }
        await model.catchUp()
        #expect(model.story == .margin(margin.id))
        try await model.file.save()
        let saved = try storage.word("a.docx")
        #expect(try saved.shows("gövre"))
        #expect(!saved.margins.contains { $0.text.contains("gövre") })
    }

    @Test func savesPictures() async throws {
        let model = try await open()
        let data = Data([1, 2, 3])
        let name = model.pictures.add(WordEdits.Media(data, kind: "png"))
        #expect(await page.pictures(name) == WordPictureData(data: data, type: "image/png"))
        #expect(await page.pictures("new-9") == nil)
        #expect(model.pictures.added.count == 1 && model.pictures.add(WordEdits.Media(data, kind: "png")) != name)
    }

    // MARK: The page stops

    @Test func startsThePageAgain() async throws {
        let model = try await open()
        try page.write("Üýtgedildi")
        page.stop()
        #expect(model.phase == .opening)
        page.error = nil
        #expect(await eventually { model.phase == .ready })
        #expect(page.blocks.count == 2)
        #expect(model.file.notice?.contains("start again") == true)
        #expect(await model.file.close())
        #expect(try storage.word("a.docx").shows("Üýtgedildi"))
    }

    @Test func waitsInTheBackground() async throws {
        let model = try await open()
        model.isActive = false
        page.stop()
        try await Task.sleep(for: .milliseconds(50))
        #expect(page.opened.count == 1)
        page.error = nil
        model.isActive = true
        #expect(await eventually { model.phase == .ready })
        #expect(page.opened.count == 2 && model.file.notice == nil)
    }

    /// Something in the file may be too much for the page every time.
    @Test func givesUpAfterAWhile() async throws {
        let model = try await open()
        try page.write("Üýtgedildi")
        for _ in 0..<WordModel.stopLimit {
            page.stop()
            page.error = nil
            #expect(await eventually { model.phase == .ready })
        }
        page.stop()
        guard case .failed = model.phase else { Issue.record("It goes on"); return }
        // What the page has sent before is safe.
        #expect(await model.file.close())
        #expect(try storage.word("a.docx").shows("Üýtgedildi"))
        page.error = nil
        await model.open(in: page)
        #expect(model.phase == .ready && page.blocks.count == 2)
    }

    // MARK: In the hub

    @Test func theHubOpensIt() async throws {
        try storage.word("a.docx", "Şertnama")
        let hub = try storage.hub()
        await hub.open(try await storage.item("a.docx"))
        let document = try #require(hub.document?.word)
        await document.open(in: page)
        try page.write("Üýtgedildi")
        // Another app opens a file. The changes in this one are saved first.
        await hub.receive(try storage.folder.file("Cloud/b.pdf", "b"))
        #expect(hub.document?.pdf?.name == "b.pdf")
        #expect(try storage.word("a.docx").shows("Üýtgedildi"))
        // The old format is only shown.
        try storage.file("a.doc", "x")
        hub.document = nil
        await hub.open(try await storage.item("a.doc"))
        #expect(hub.document == nil && hub.preview != nil)
    }

    @Test func theHubMakesANewOne() async throws {
        let hub = try storage.hub()
        await hub.createWordFile(named: "Şertnama", in: FilePath())
        let path = try #require(hub.document?.path)
        #expect(path.name == "Şertnama.docx")
        #expect(try storage.word("Şertnama.docx").margins.count == 2)
        await hub.createWordFile(named: "a/b", in: FilePath())
        #expect(hub.problem?.message == StorageError.invalidName.localizedDescription)
    }

    // MARK: Things to insert

    @Test func fitsPicturesOnThePage() async throws {
        let model = try await open()
        await model.insert(PictureFile(data: Data([1]), kind: "png", width: 100, height: 50))
        let width = try #require(model.word?.sections.first?.textWidth)
        await model.insert(PictureFile(data: Data([2]), kind: "jpeg", width: width * 4, height: width))
        await model.insert(PictureFile(data: Data([3]), kind: "jpeg", width: 100, height: 0))
        #expect(page.commands == [
            .picture("new-1", width: 100, height: 50),
            .picture("new-2", width: (width * 100).rounded() / 100, height: (width * 25).rounded() / 100),
        ])
        #expect(model.pictures.picture("new-2")?.type == "image/jpeg")
        let half = try #require(model.size(of: WordSelection.Picture(width: 200, height: 100), part: 0.5))
        #expect(abs(half.width - width / 2) < 0.01 && abs(half.height - width / 4) < 0.01)
        #expect(model.size(of: WordSelection.Picture(), part: 0.5) == nil)
    }

    private nonisolated static let links: [(String, String?)] = [
        ("example.com", "https://example.com"), (" https://intranet/a ", "https://intranet/a"),
        ("example.com:8080/a", "https://example.com:8080/a"), ("info@example.com", "mailto:info@example.com"),
        ("https://example.com/@user", "https://example.com/@user"), ("tel:+99312", "tel:+99312"),
        ("#Annex", "#Annex"), ("https://пример.рф/договор", "https://пример.рф/договор"),
        ("", nil), ("word", nil), ("two words.com", nil), ("javascript:alert(1)", nil), ("https://", nil),
        ("tel:", nil),
    ]

    @Test(arguments: links) func understandsAddresses(typed: String, address: String?) {
        #expect(WordAddress(typed: typed)?.text == address)
    }

    // MARK: Buttons

    @Test func runsCommands() async throws {
        let model = try await open()
        #expect(await model.run(.toggle(.bold)))
        page.isUseful = false
        #expect(await !model.run(.undo))
        #expect(page.commands == [.toggle(.bold), .undo] && model.file.problem == nil)
        page.onEvent?(.selection(WordSelection(isBold: true)))
        #expect(model.selection.isBold)
        await model.setPaper(true)
        #expect(page.isPaper == true && model.preferences.isPaper)
        page.error = .failed("x")
        #expect(await !model.run(.redo))
        #expect(model.file.problem != nil)
    }

    @Test func findsAndReplaces() async throws {
        let model = try await open()
        page.found = WordFound(count: 3, current: 0)
        model.search.query = "Türkmen"
        await model.find()
        #expect(model.search.found == WordFound(count: 3, current: 0) && !model.search.hasFoundNothing)
        await model.moveFound(by: -1)
        #expect(model.search.found.current == 2)
        model.search.replacement = "Türkmenistan"
        page.found.count = 2
        await model.replaceFound()
        #expect(page.commands == [.replace(with: "Türkmenistan")] && model.search.found.count == 2)
        page.found = WordFound()
        #expect(await model.replaceAllFound() == 2)
        #expect(model.search.hasFoundNothing)
        await model.endSearch()
        #expect(model.search.query.isEmpty && !model.search.hasFoundNothing)
    }
}

/// Comments belong to the app. The page only knows where they are.
@MainActor
struct WordCommentsTests {
    private let storage: TestLibrary
    private let page = TestWordPage()
    private let old = WordComment(
        id: 4, author: "Aýna", date: Date(timeIntervalSince1970: 1_798_640_100), text: "Barla"
    )

    init() async throws {
        storage = try await TestLibrary()
    }

    private func open() async throws -> WordModel {
        try storage.word("a.docx", "Şertnama", comments: [old])
        page.words = [WordCommentedWords(id: 4, text: "Şertnama")]
        let model = try storage.wordModel("a.docx")
        model.preferences.author = "Мерет"
        await model.open(in: page)
        #expect(await model.notes() == [WordNote(comment: old, words: "Şertnama")])
        return model
    }

    @Test func addsAndChanges() async throws {
        let model = try await open()
        await model.addComment("Dogry")
        #expect(page.commands == [.addComment(5)] && model.file.hasUnsavedChanges)
        page.words = [WordCommentedWords(id: 5, text: "Şert"), WordCommentedWords(id: 4, text: "nama")]
        let notes = await model.notes()
        #expect(notes.map(\.words) == ["Şert", "nama"] && notes.map(\.comment.author) == ["Мерет", "Aýna"])
        try await model.file.save()
        model.change(old, to: old.text)
        #expect(!model.file.hasUnsavedChanges)
        model.change(old, to: "Barlandy")
        #expect(await model.file.close())
        #expect(try storage.word("a.docx").comments.map(\.text) == ["Barlandy"], "The page never wrote the new one")
    }

    @Test func needsWords() async throws {
        let model = try await open()
        page.isUseful = false
        await model.addComment("x")
        #expect(model.comments == [old] && !model.file.hasUnsavedChanges)
        #expect(model.file.problem == WordCommentError.noWords.localizedDescription)
    }

    @Test func deletesAndBringsBack() async throws {
        let model = try await open()
        await model.delete(old)
        page.words = []
        #expect(page.commands == [.removeComment(4)])
        #expect(await model.notes().isEmpty)
        try await model.file.save()
        #expect(try storage.word("a.docx").comments.isEmpty)
        // "Undo" in the page.
        page.words = [WordCommentedWords(id: 4, text: "Şertnama")]
        #expect(await model.notes().map(\.comment) == [old])
        try page.write("x")
        #expect(await model.file.close())
        #expect(try storage.word("a.docx").comments == [old])
    }

    /// Such as one in a footnote, which the page does not show.
    @Test func showsCommentsWithoutWords() async throws {
        try storage.word("a.docx", "Şertnama", comments: [old])
        let model = try storage.wordModel("a.docx")
        await model.open(in: page)
        #expect(await model.notes() == [WordNote(comment: old, words: nil)])
        await model.delete(old)
        #expect(await model.notes().isEmpty)
    }
}
