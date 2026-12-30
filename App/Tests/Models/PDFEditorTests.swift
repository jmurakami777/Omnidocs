import Foundation
import PDFCore
import Testing
@testable import OmniDocs

@MainActor
struct PDFEditorTests {
    /// Page 0 stands upright, page 1 is turned clockwise by a quarter.
    static let contents = PDFContents(
        pages: [
            PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 600, height: 800)),
            PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 600, height: 800), turn: 90),
        ],
        marks: [
            PDFMark(
                page: PDFPageID(0), content: .highlight([PDFArea(x: 0, y: 0, width: 9, height: 9)]),
                area: PDFArea(x: 0, y: 0, width: 9, height: 9), color: .yellow,
                origin: PDFMark.Origin(page: PDFPageID(0), index: 2)
            ),
        ],
        form: form
    )

    private static let form = PDFForm([
        field("name", .text(isMultiline: false, limit: nil), .text("Aman"), y: 700),
        field("agree", .checkbox(on: "Yes"), .choice(nil), y: 600, choice: "Yes"),
        PDFField(
            name: "size", kind: .radio(["s", "l"].map { PDFField.Option(value: $0, title: $0) }),
            places: [place(y: 500, choice: "s"), place(y: 450, choice: "l")], value: .choice("s")
        ),
        PDFField(
            name: "locked", kind: .checkbox(on: "Yes"), places: [place(y: 400, choice: "Yes")], isReadOnly: true,
            value: .choice(nil)
        ),
        field("signature", .signature, .text(""), y: 300),
    ])

    private static func field(
        _ name: String, _ kind: PDFField.Kind, _ value: PDFFieldValue, y: Double, choice: String? = nil
    ) -> PDFField {
        PDFField(name: name, kind: kind, places: [place(y: y, choice: choice)], value: value)
    }

    private static func place(y: Double, choice: String? = nil) -> PDFField.Place {
        PDFField.Place(page: 0, area: PDFArea(x: 100, y: y, width: 100, height: 40), choice: choice)
    }

    /// Every letter is a square, and there are as many lines as needed.
    static let measure: PDFEditor.TextMeasure = { text, size, limit in
        let needed = Double(text.count) * size, width = min(needed, limit)
        return PDFSize(width: width, height: (needed / width).rounded(.up) * size)
    }

    private let page = PDFPageID(0), turned = PDFPageID(1)
    private let editor: PDFEditor

    init() throws {
        let store = try #require(UserDefaults(suiteName: "PDFEditorTests-\(UUID().uuidString)"))
        editor = PDFEditor(
            contents: Self.contents, preferences: PDFPreferences(store: store), measure: Self.measure
        )
    }

    private var marks: [PDFMark] { editor.changes.marks }

    // MARK: Adding

    @Test func marksWords() throws {
        let lines = [PDFArea(x: 50, y: 700, width: 200, height: 12), PDFArea(x: 50, y: 685, width: 90, height: 12)]
        editor.mark(lines, on: page)
        #expect(marks.isEmpty, "Without a tool nothing happens")
        for tool in [PDFTool.highlight, .underline, .strikeout, .blackOut] {
            editor.tool = tool
            editor.mark(lines, on: page)
            editor.mark([], on: page)
        }
        #expect(marks.map(\.content) == [.highlight(lines), .underline(lines), .strikeout(lines), .cover(lines)])
        #expect(marks.prefix(3).map(\.color) == [.yellow, .green, .red])
        #expect(try #require(marks.first).area == PDFArea(x: 50, y: 685, width: 200, height: 27))
        #expect(editor.changes.covers == [page: lines] && editor.changes.withoutCovers.marks.count == 3)
    }

    @Test func drawsShapes() throws {
        let start = PDFPoint(x: 100, y: 200), end = PDFPoint(x: 300, y: 100)
        #expect(editor.shape(from: start, to: end, on: page) == nil)
        for tool in PDFTool.allCases {
            editor.tool = tool
            editor.draw(from: start, to: end, on: page)
            editor.draw(from: start, to: PDFPoint(x: 101, y: 201), on: page)
        }
        let area = PDFArea(x: 100, y: 100, width: 200, height: 100)
        #expect(marks.count == 5)
        #expect(marks.prefix(2).map(\.content) == [.rectangle, .ellipse])
        #expect(marks.prefix(2).allSatisfy { $0.area == area })
        #expect(marks.last?.content == .cover([area]))
        guard case .line(let from, let to, true) = marks[3].content else {
            Issue.record("No arrow")
            return
        }
        #expect(marks[3].area.point(at: from).distance(to: start) < 0.001)
        #expect(marks[3].area.point(at: to).distance(to: end) < 0.001)
    }

    @Test func remembersTheStyleOfEveryTool() {
        editor.tool = .pen
        editor.setColor(.violet)
        editor.setSize(6)
        editor.tool = .text
        #expect(editor.style == PDFTool.text.defaultStyle)
        editor.draw([[PDFPoint(x: 1, y: 1), PDFPoint(x: 50, y: 50)], []], on: page)
        #expect(marks.first?.color == .violet && marks.first?.lineWidth == 6)
        #expect(editor.preferences.style(of: .pen) == PDFTool.Style(color: .violet, size: 6))
        editor.draw([], on: page)
        #expect(marks.count == 1)
    }

    @Test func asksForTheWords() throws {
        editor.tool = .text
        editor.place(at: PDFPoint(x: 500, y: 400), on: page)
        let question = try #require(editor.question)
        #expect(editor.suggestion(for: question).isEmpty && question.title == "Text")
        editor.answer(question, with: " \n")
        #expect(marks.isEmpty)
        editor.answer(question, with: " Sözüň soňy ")
        #expect(marks.first?.content == .text("Sözüň soňy", size: 14))
        // Ten letters need 140, but only 100 are left up to the edge.
        #expect(marks.first?.area == PDFArea(x: 500, y: 372, width: 100, height: 28))
        #expect(editor.tool == .select && editor.selection == marks.first)

        editor.tool = .note
        editor.place(at: PDFPoint(x: 5, y: 795), on: page)
        editor.answer(try #require(editor.question), with: "")
        #expect(marks.last?.content == .note(""))
        #expect(marks.last?.area == PDFArea(x: 0, y: 776, width: 24, height: 24))
    }

    /// On a page that is turned clockwise, "right" is up in the units of the page.
    @Test func writesUprightOnTurnedPages() {
        editor.answer(.text(turned, PDFPoint(x: 100, y: 100)), with: "abc")
        #expect(marks.first?.turn == 90)
        #expect(marks.first?.area == PDFArea(x: 100, y: 100, width: 14, height: 42))
        editor.tool = .stamp
        editor.stamp = "SENE"
        editor.place(at: PDFPoint(x: 300, y: 300), on: turned)
        #expect(marks.last?.area == PDFArea(x: 285, y: 250, width: 30, height: 100))
    }

    @Test func placesStampsAndSignatures() throws {
        editor.tool = .stamp
        editor.stamp = "SENE"
        editor.place(at: PDFPoint(x: 300, y: 300), on: page)
        #expect(marks.first?.area == PDFArea(x: 250, y: 285, width: 100, height: 30))
        #expect(editor.selection?.text == "SENE")

        editor.tool = .signature
        editor.place(at: PDFPoint(x: 590, y: 5), on: page)
        #expect(marks.count == 1, "There is no signature yet")
        editor.signature = try Self.signature()
        editor.place(at: PDFPoint(x: 590, y: 5), on: page)
        #expect(marks.last?.area == PDFArea(x: 440, y: 0, width: 160, height: 80))
        #expect(PDFSignature(points: [], lineWidth: 1) == nil)
    }

    /// Twice as wide as high.
    private static func signature() throws -> PDFSignature {
        try #require(PDFSignature(points: [[PDFPoint(x: 0, y: 0), PDFPoint(x: 97, y: 47)]], lineWidth: 1))
    }

    // MARK: Changing

    @Test func changesWords() throws {
        editor.tool = .text
        editor.answer(.text(page, PDFPoint(x: 100, y: 400)), with: "abc")
        editor.setSize(20)
        #expect(editor.style.size == 20 && marks.first?.area.width == 60)
        #expect(editor.preferences.style(of: .text).size == 14, "Only this text has changed")
        let question = PDFEditor.Question.change(try #require(marks.first))
        #expect(editor.suggestion(for: question) == "abc" && question.title == "Text")
        editor.answer(question, with: "abcde")
        #expect(marks.map(\.content) == [.text("abcde", size: 20)])
        #expect(marks.first?.area == PDFArea(x: 100, y: 380, width: 100, height: 20))

        // Narrower means higher.
        let edge = PDFPoint(x: 200, y: 390)
        editor.drag(.side(isRight: true), from: edge, to: PDFPoint(x: 165, y: 0), isFirstStep: true)
        #expect(marks.first?.area == PDFArea(x: 100, y: 360, width: 65, height: 40))
        editor.answer(.change(try #require(marks.first)), with: "")
        #expect(marks.isEmpty && editor.selection == nil)

        editor.answer(.note(page, PDFPoint(x: 100, y: 100)), with: "Заметка")
        let note = PDFEditor.Question.change(try #require(marks.first))
        #expect(note.title == "Note")
        editor.answer(note, with: "")
        #expect(marks.first?.text?.isEmpty == true)
    }

    @Test func oneMovementIsOneStep() throws {
        editor.tool = .rectangle
        editor.draw(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 100, y: 50), on: page)
        let old = try #require(marks.first), start = PDFPoint(x: 50, y: 25)
        editor.select(old)
        editor.drag(nil, from: start, to: start, isFirstStep: true)
        for step in 1...5 {
            editor.drag(nil, from: start, to: PDFPoint(x: 50 + Double(step) * 10, y: 25), isFirstStep: step == 1)
        }
        #expect(marks.first?.area.x == 50 && editor.selection == marks.first)
        editor.undo()
        #expect(marks == [old] && editor.selection == old)
        editor.redo()
        #expect(marks.first?.area.x == 50)
        editor.duplicateSelection()
        #expect(marks.count == 2 && editor.selection == marks.last)
        editor.deleteSelection()
        #expect(marks.count == 1 && editor.selection == nil)
        editor.deleteSelection()
        for _ in 0..<4 { editor.undo() }
        #expect(marks.isEmpty && !editor.history.canUndo)
    }

    @Test func dragsHandles() throws {
        editor.tool = .rectangle
        editor.draw(from: PDFPoint(x: 100, y: 100), to: PDFPoint(x: 200, y: 200), on: page)
        editor.select(marks.first)
        let corner = PDFHandle.corner(isRight: true, isTop: true)
        editor.drag(corner, from: PDFPoint(x: 200, y: 200), to: PDFPoint(x: 260, y: 230), isFirstStep: true)
        editor.drag(corner, from: PDFPoint(x: 200, y: 200), to: PDFPoint(x: 300, y: 250), isFirstStep: false)
        #expect(marks.first?.area == PDFArea(x: 100, y: 100, width: 200, height: 150))
        editor.undo()
        #expect(marks.first?.area == PDFArea(x: 100, y: 100, width: 100, height: 100))
        // Nothing leaves the page.
        editor.drag(nil, from: PDFPoint(x: 150, y: 150), to: PDFPoint(x: -500, y: 5_000), isFirstStep: true)
        #expect(marks.first?.area == PDFArea(x: 0, y: 700, width: 100, height: 100))
    }

    /// Something that was in the file before.
    @Test func changesMarksOfTheFile() throws {
        let old = try #require(Self.contents.marks.first), origin = try #require(old.origin)
        #expect(editor.marks(on: page) == [old] && editor.marks(on: turned).isEmpty)
        editor.select(editor.mark(at: PDFPoint(x: 5, y: 5), on: page, tolerance: 2))
        #expect(editor.selection == old)
        editor.drag(nil, from: PDFPoint(x: 5, y: 5), to: PDFPoint(x: 10, y: 10), isFirstStep: true)
        #expect(!editor.history.canUndo, "A highlight cannot leave its words")
        editor.setColor(.green)
        #expect(marks == [old.with(color: .green)] && editor.changes.removed == [origin])
        #expect(editor.marks(on: page) == marks)
        editor.undo()
        #expect(marks.isEmpty && editor.changes.removed.isEmpty && editor.selection == old)
        editor.deleteSelection()
        #expect(editor.marks(on: page).isEmpty && editor.changes.removed == [origin] && editor.selection == nil)
        editor.setColor(.red)
        editor.setSize(3)
        editor.tool = nil
        editor.setColor(.red)
        #expect(marks.isEmpty)
    }

    @Test func erasesTheUppermostMark() {
        editor.tool = .rectangle
        editor.draw(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 100, y: 50), on: page)
        editor.erase(at: PDFPoint(x: 300, y: 300), on: page, tolerance: 5)
        #expect(editor.marks(on: page).count == 2)
        editor.erase(at: PDFPoint(x: 5, y: 5), on: page, tolerance: 5)
        #expect(marks.isEmpty && editor.marks(on: page).count == 1)
        editor.erase(at: PDFPoint(x: 5, y: 5), on: page, tolerance: 5)
        #expect(editor.marks(on: page).isEmpty)
    }

    /// An earlier version had areas that are not blacked out yet.
    @Test func goesOnWithAreasToBlackOut() throws {
        let area = PDFArea(x: 1, y: 2, width: 3, height: 4)
        let cover = PDFMark(page: turned, content: .cover([area]), area: area, color: .black)
        let next = PDFEditor(
            contents: Self.contents, covers: [cover], preferences: editor.preferences, measure: Self.measure
        )
        #expect(next.changes.covers == [turned: [area]] && !next.history.canUndo)
        next.delete(cover)
        #expect(next.changes == PDFChanges(pageCount: 2))
    }

    // MARK: Form

    private func field(_ name: String) throws -> PDFField {
        try #require(Self.contents.form.fields.first { $0.name == name })
    }

    @Test func typingIsOneStep() throws {
        let name = try field("name")
        editor.tool = .rectangle
        editor.draw(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 100, y: 50), on: page)
        // The keyboard reports the old text first.
        for text in ["Aman", "Aman A", "Aman Am"] { editor.fill(name, with: .text(text)) }
        #expect(editor.value(of: name) == .text("Aman Am"))
        editor.undo()
        #expect(editor.value(of: name) == .text("Aman") && marks.count == 1, "The rectangle was another step")
        editor.redo()
        editor.fill(name, with: .text("B"))
        editor.undo()
        #expect(editor.value(of: name) == .text("Aman Am"))
    }

    @Test func pressesButtons() throws {
        let agree = try field("agree"), size = try field("size"), name = try field("name"), locked = try field("locked")
        #expect(editor.press(agree, at: agree.places[0]) && editor.value(of: agree) == .choice("Yes"))
        #expect(editor.press(agree, at: agree.places[0]) && editor.value(of: agree) == .choice(nil))
        #expect(editor.press(size, at: size.places[1]) && editor.value(of: size) == .choice("l"))
        #expect(!editor.press(name, at: name.places[0]) && !editor.press(locked, at: locked.places[0]))
        #expect(editor.value(of: locked) == .choice(nil))
        for _ in 0..<3 { editor.undo() }
        #expect(editor.changes == PDFChanges(pageCount: 2))
    }

    @Test func signsInTheField() throws {
        let place = try field("signature").places[0]
        editor.sign(place, with: try Self.signature())
        // Twice as wide as high, in a field that is 40 high.
        #expect(marks.first?.area.center == place.area.center)
        #expect(abs((marks.first?.area.height ?? 0) - 36) < 0.001)
        #expect(editor.selection == marks.first)
    }

    // MARK: Tools

    @Test func everyToolHasANameAndAPicture() {
        #expect(Set(PDFTool.allCases.map(\.title)).count == PDFTool.allCases.count)
        #expect(Set(PDFTool.allCases.map(\.symbol)).count == PDFTool.allCases.count)
        #expect(PDFTool.allCases.allSatisfy { !$0.hint.isEmpty })
        #expect(PDFTool.allCases.filter { !$0.hasStyle } == [.select, .eraser, .blackOut])
        #expect(PDFTool.allCases.filter(\.hasLineWidth) == [.pen, .rectangle, .ellipse, .line, .arrow])
        #expect(PDFTool.allCases.filter(\.hasTextSize) == [.text])
        let others = PDFTool.allCases.filter { !$0.marksWords && !$0.isDragged && !$0.isPlaced }
        #expect(others == [.select, .pen, .eraser])
    }
}

@MainActor
struct PDFSignaturesTests {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    private func signature(_ end: Double) throws -> PDFSignature {
        try #require(PDFSignature(points: [[PDFPoint(x: 0, y: 0), PDFPoint(x: end, y: 10)]], lineWidth: 2))
    }

    @Test func remembersSignatures() throws {
        let file = folder.appendingPathComponent("Private/signatures.json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PDFSignatures(file: file)
        store.load()
        let first = try signature(10), second = try signature(20)
        store.add(first)
        store.add(second)
        #expect(store.all == [second, first] && store.problem == nil)

        let again = PDFSignatures(file: file)
        again.load()
        #expect(again.all == [second, first])
        again.delete(second)
        #expect(again.all == [first])
        for _ in 0..<20 { again.add(first) }
        #expect(again.all.count == PDFSignatures.limit)
    }

    @Test func keepsWhatItCannotRead() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("signatures.json")
        try Data("damaged".utf8).write(to: file)
        let store = PDFSignatures(file: file)
        store.load()
        #expect(store.problem != nil)
        store.add(try signature(10))
        #expect(try Data(contentsOf: file) == Data("damaged".utf8))
    }
}
