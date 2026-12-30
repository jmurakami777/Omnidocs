import Foundation
import SlideCore
import StorageCore
import Testing
@testable import OmniDocs

@MainActor
struct SlideModelTests {
    private let test: TestLibrary

    init() async throws { test = try await TestLibrary() }

    private func url(_ name: String) -> URL { test.url(name) }

    private func open(_ name: String = "Meýilnama.pptx") async throws -> SlideModel {
        if !FileManager.default.fileExists(atPath: url(name).path) {
            try DemoSlides.write(to: url(name), picture: Data([0x89, 0x50, 0x4E, 0x47]))
        }
        let file = DocumentFile(
            path: FilePath(.workspace, [name]), folder: FilePath(), library: test.library, jobs: JobCenter(),
            questions: Prompt(pause: .zero)
        )
        let model = SlideModel(file: file, tools: TestLibrary.slides)
        await model.open()
        try #require(model.phase == .ready)
        return model
    }

    private func titles(_ model: SlideModel) -> [String] {
        model.slides.map { model.deck?.scene(of: $0.id)?.texts.first ?? "" }
    }

    /// As if the keyboard had written it.
    private func type(_ words: String, _ model: SlideModel) throws {
        let typing = try #require(model.typing), old = typing.text.properties(at: typing.selection.lowerBound)
        let text = SlideTextEdit(paragraphs: words.split(separator: "\n").map { line in
            .init(runs: [.init(text: String(line), properties: typing.next ?? old)], properties: nil)
        })
        model.typed(text, selection: words.utf16.count..<words.utf16.count)
    }

    /// PowerPoint shall open it too, so the picture has to be a real one.
    @Test func writesTheDemoForPowerPoint() throws {
        guard let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"] else { return }
        let picture = try #require(Data(base64Encoded: """
            iVBORw0KGgoAAAANSUhEUgAAAAQAAAADCAIAAAA7ljmRAAAAGElEQVR4nGOQq8iDIwa5BXlwxCB3Ig+O\
            AP5fDhGsWoEQAAAAAElFTkSuQmCC
            """))
        try DemoSlides.write(to: URL(filePath: folder).appending(path: "deck-demo.pptx"), picture: picture)
    }

    // MARK: Slides

    @Test func opensAndGoesThroughTheSlides() async throws {
        let model = try await open()
        #expect(titles(model) == ["Meselename", "Çykyşlar", "Türkmenistan · 서울", "Приложение"])
        #expect(model.index == 0 && !model.file.hasUnsavedChanges)
        await model.goOn(by: 1)
        #expect(model.index == 1 && model.notes.hasPrefix("Welcome"))
        await model.goOn(by: -5)
        #expect(model.index == 1)
    }

    @Test func slidesAreAddedMovedAndDeleted() async throws {
        let model = try await open()
        let list = model.slides[1].id
        await model.show(slide: list)
        await model.duplicate(slide: list)
        #expect(model.index == 2 && titles(model).filter { $0 == "Çykyşlar" }.count == 2)
        await model.move(slide: list, to: 0)
        #expect(titles(model).prefix(2) == ["Çykyşlar", "Meselename"])
        await model.addSlide()
        #expect(model.slides.count == 6 && model.scene?.items.first?.isEmptyPlaceholder == true)
        let new = model.slide
        await model.delete(slide: new)
        #expect(model.slides.count == 5 && model.slide != new)
        await model.toggleHidden(slide: list)
        #expect(model.slides.first?.isHidden == true && model.state?.undoTitle == "Hide slide")
        for _ in 0..<5 { await model.undo() }
        #expect(titles(model) == ["Meselename", "Çykyşlar", "Türkmenistan · 서울", "Приложение"])
    }

    // MARK: Writing

    @Test func typedTextIsInTheFile() async throws {
        let model = try await open(), title = try #require(model.scene?.items.first?.id)
        await model.beginTyping(.shape(title))
        #expect(model.typing?.text.flat == "Meselename" && model.typing?.selection == 10..<10)
        try type("Täze at\n새 제목", model)
        await model.endTyping()
        #expect(model.typing == nil && titles(model)[0] == "Täze at\n새 제목")
        try await model.file.save()
        let saved = try Deck(url("Meýilnama.pptx"))
        #expect(saved.scene(of: saved.slides[0].id)?.texts.first == "Täze at\n새 제목" && !model.file.hasUnsavedChanges)
        await model.undo()
        #expect(titles(model)[0] == "Meselename")
    }

    /// Another slide can have a shape with the same number.
    @Test func textStaysOnItsSlide() async throws {
        let model = try await open(), title = try #require(model.scene?.items.first?.id), other = model.slides[1].id
        await model.beginTyping(.shape(title))
        try type("Täze at", model)
        await model.change("Go on", slide: { _ in other }) { _ in }
        #expect(model.slide == other && model.item == nil)
        await model.endTyping()
        #expect(titles(model).prefix(2) == ["Täze at", "Çykyşlar"])
    }

    @Test func notesAreSaved() async throws {
        let model = try await open(), first = model.slide
        model.writeNotes("Salam")
        #expect(model.notes == "Salam" && model.deck?.notes(of: first) != "Salam")
        await model.goOn(by: 1)
        #expect(model.deck?.notes(of: first) == "Salam" && model.notes.hasPrefix("Welcome"))
        model.writeNotes("Привет")
        try await model.file.save()
        let saved = try Deck(url("Meýilnama.pptx"))
        #expect(saved.slides.prefix(2).map { saved.notes(of: $0.id) } == ["Salam", "Привет"])
        // "Undo" takes back what the field shows, also when nothing of it is in the deck yet.
        model.writeNotes("한국어")
        await model.undo()
        #expect(model.notesDraft == nil && model.notes != "한국어")
        // The slide goes, and its notes with it.
        model.writeNotes("gone")
        await model.change("Delete slide") { [slide = model.slide] in $0.deleteSlide(slide) }
        await model.endNotes()
        #expect(model.notesDraft == nil && model.file.problem == nil && !model.slides.contains {
            model.deck?.notes(of: $0.id) == "gone"
        })
    }

    /// Saving in the middle of a sentence keeps the keyboard open.
    @Test func savesWhileSomebodyTypes() async throws {
        let model = try await open(), title = try #require(model.scene?.items.first?.id)
        await model.beginTyping(.shape(title))
        try type("Салам", model)
        try await model.file.save()
        #expect(model.typing != nil)
        #expect(try Deck(url("Meýilnama.pptx")).scene(of: model.slide)?.texts.first == "Салам")
    }

    @Test func nextLetterIsBold() async throws {
        let model = try await open(), title = try #require(model.scene?.items.first?.id)
        await model.beginTyping(.shape(title))
        var bold = SlideRunChange()
        bold.isBold = true
        await model.format(bold)
        #expect(model.letters?.isBold == true && model.typing?.text.flat == "Meselename")
        try type("A", model)
        #expect(model.typing?.next == nil)
        await model.endTyping()
        #expect(model.scene?.items.first?.text?.paragraphs.first?.runs.first?.look.isBold == true)
    }

    @Test func chosenLettersGetALook() async throws {
        let model = try await open(), title = try #require(model.scene?.items.first?.id)
        await model.beginTyping(.shape(title))
        model.typing?.selection = 0..<4
        var change = SlideRunChange()
        change.color = .rgb(0xC00000)
        await model.format(change)
        var center = SlideParagraphChange()
        center.alignment = .right
        await model.format(center)
        #expect(model.typing?.revision == 2 && model.letters?.color.rgb == 0xC00000)
        #expect(model.paragraph?.alignment == .right)
        await model.endTyping()
        let runs = model.scene?.items.first?.text?.paragraphs.first?.runs ?? []
        #expect(runs.map(\.text) == ["Mese", "lename"] && runs.first?.look.color.rgb == 0xC00000)
        #expect(runs.last?.look.color.rgb != 0xC00000)
    }

    @Test func boxGrowsWithItsText() async throws {
        let model = try await open()
        await model.add(.text)
        let item = try #require(model.item), before = try #require(model.scene?.item(item)?.frame)
        #expect(model.typing?.place == .shape(item))
        try type(String(repeating: "Uzyn setir. ", count: 40), model)
        await model.endTyping()
        let after = try #require(model.scene?.item(item)?.frame)
        #expect(after.height > before.height * 2 && after.y == before.y && after.width == before.width)
    }

    // MARK: Shapes

    @Test func shapesAreChanged() async throws {
        let model = try await open()
        await model.add(.shape("ellipse"))
        let id = try #require(model.item), start = try #require(model.chosen?.frame)
        await model.nudge(4, 0)
        await model.nudge(4, 0)
        #expect(model.chosen?.frame.x == start.x + 8)
        await model.undo()
        // Both steps were one.
        #expect(model.chosen?.frame.x == start.x)
        await model.fill(.rgb(0x00B050))
        #expect(model.chosen?.fill == .color(SlideColor(0x00B050)))
        await model.explain("Ýaşyl tegelek")
        #expect(model.chosen?.spoken == "Ýaşyl tegelek")
        await model.duplicateItem()
        #expect(model.item != id && model.scene?.items.count == 4)
        await model.order(.back)
        #expect(model.scene?.items.first?.id == model.item)
        await model.deleteItem()
        #expect(model.item == nil && model.scene?.items.count == 3)
    }

    @Test func picturesKeepTheirShape() async throws {
        let model = try await open(), data = Data([1, 2, 3])
        await model.add(PictureFile(data: data, kind: "png", width: 4_000, height: 1_000))
        let frame = try #require(model.chosen?.frame)
        #expect(abs(frame.width / frame.height - 4) < 0.01 && frame.width < 700)
    }

    @Test func themeAndBackgroundChange() async throws {
        let model = try await open(), design = try #require(Deck.Design.all.last)
        await model.setDesign(design)
        #expect(model.deck?.design(of: model.slide) == design)
        await model.setBackground(.paint(.rgb(0x002060)), isForAll: false)
        #expect(model.scene?.background == .color(SlideColor(0x002060)))
    }

    // MARK: Files

    @Test func exportsAPDFWithoutHiddenSlides() async throws {
        let model = try await open()
        await model.exportPDF()
        let pages = try String(contentsOf: url("Meýilnama.pdf"), encoding: .utf8).split(separator: " ")
        #expect(pages.count == 3 && model.file.notice?.contains("Meýilnama.pdf") == true)
    }

    @Test func damagedFileSaysSo() async throws {
        try test.file("a.pptx", "Salam")
        let hub = try test.hub()
        let model = try #require(hub.document(for: FilePath(.workspace, ["a.pptx"]))?.slides)
        await model.open()
        guard case .failed(let message) = model.phase else { throw SlideProblem.empty }
        #expect(!message.isEmpty)
        #expect(hub.document(for: FilePath(.workspace, ["a.ppt"])) == nil)
    }

    @Test func hubMakesANewPresentation() async throws {
        let hub = try test.hub()
        await hub.createPresentation(named: "발표 Доклад", in: FilePath())
        let model = try #require(hub.document?.slides)
        await model.open()
        #expect(model.file.name == "발표 Доклад.pptx" && model.slides.count == 1)
    }

    // MARK: Slideshow

    @Test func showGoesOnWithoutHiddenSlides() async throws {
        let model = try await open(), deck = try #require(model.deck)
        let begin = Date(timeIntervalSince1970: 0)
        let show = PresenterModel(deck, slide: deck.slides[1].id, start: begin)
        #expect(show.slides.count == 3 && show.index == 1 && show.notes.hasPrefix("Welcome"))
        show.draw(CGPoint(x: 0.1, y: 0.1), isNew: true)
        show.draw(CGPoint(x: 0.2, y: 0.1), isNew: false)
        #expect(show.drawn.count == 1 && show.drawn[0].points.count == 2)
        #expect(show.goOn() && show.isLast && show.drawn.isEmpty && show.next == nil)
        #expect(!show.goOn())
        show.isBlack = true
        // The first step only brings the slide back.
        #expect(show.goOn(by: -1) && !show.isBlack && show.index == 2)
        #expect(show.goOn(by: -1) && show.drawn.count == 1)
        show.undoStroke()
        show.undoStroke()
        #expect(show.drawn.isEmpty)
        #expect(show.time(at: begin.addingTimeInterval(247)) == "4:07")
        #expect(show.time(at: begin.addingTimeInterval(3_753)) == "1:02:33")
        // From a hidden slide, the show has nowhere to go on and begins anew.
        #expect(PresenterModel(deck, slide: deck.slides[3].id).index == 0)
    }
}
