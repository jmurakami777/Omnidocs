import Foundation
import PDFCore
import Testing
@testable import OmniDocsModels

@MainActor
struct PDFEditorTests {
    private let page = PDFPageID(0)
    private let editor: PDFEditor

    init() throws {
        let store = try #require(UserDefaults(suiteName: "PDFEditorTests-\(UUID().uuidString)"))
        editor = PDFEditor(
            pageCount: 3, preferences: PDFPreferences(store: store),
            measure: PDFEditor.Measure(
                page: { _ in PDFArea(x: 0, y: 0, width: 600, height: 800) },
                // Every letter is a square, and there are as many lines as needed.
                text: { text, size, limit in
                    let width = min(Double(text.count) * size, limit)
                    return (width, (Double(text.count) * size / width).rounded(.up) * size)
                }
            )
        )
    }

    private var marks: [PDFMark] { editor.changes.marks }

    @Test func marksWords() throws {
        let lines = [PDFArea(x: 50, y: 700, width: 200, height: 12), PDFArea(x: 50, y: 685, width: 90, height: 12)]
        editor.mark(lines, on: page)
        #expect(marks.isEmpty, "Without a tool nothing happens")
        for tool in [PDFTool.highlight, .underline, .strikeout] {
            editor.tool = tool
            editor.mark(lines, on: page)
            editor.mark([], on: page)
        }
        #expect(marks.map(\.content) == [.highlight(lines), .underline(lines), .strikeout(lines)])
        #expect(marks.map(\.color) == [.yellow, .green, .red])
        #expect(try #require(marks.first).area == PDFArea(x: 50, y: 685, width: 200, height: 27))
    }

    @Test func drawsShapes() throws {
        let start = PDFPoint(x: 100, y: 200), end = PDFPoint(x: 300, y: 100)
        for tool in PDFTool.allCases {
            editor.tool = tool
            editor.draw(from: start, to: end, on: page)
            editor.draw(from: start, to: PDFPoint(x: 101, y: 201), on: page)
        }
        #expect(marks.count == 4)
        #expect(marks.prefix(2).map(\.content) == [.rectangle, .ellipse])
        #expect(marks.prefix(2).allSatisfy { $0.area == PDFArea(x: 100, y: 100, width: 200, height: 100) })
        guard case .line(let from, let to, true) = try #require(marks.last).content else {
            Issue.record("No arrow")
            return
        }
        #expect(marks[3].area.point(at: from).distance(to: start) < 0.001)
        #expect(marks[3].area.point(at: to).distance(to: end) < 0.001)
    }

    @Test func rememberesTheStyleOfEveryTool() {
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

        // Half as wide means twice as high.
        editor.moveSelection(to: PDFArea(x: 100, y: 380, width: 65, height: 20), isFirstStep: true)
        #expect(marks.first?.area == PDFArea(x: 100, y: 360, width: 65, height: 40))
        editor.answer(.change(try #require(marks.first)), with: "")
        #expect(marks.isEmpty && editor.selection == nil)

        editor.answer(.note(page, PDFPoint(x: 100, y: 100)), with: "Заметка")
        let note = PDFEditor.Question.change(try #require(marks.first))
        #expect(note.title == "Note")
        editor.answer(note, with: "")
        #expect(marks.first?.text?.isEmpty == true)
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
        editor.signature = PDFSignature(points: [[PDFPoint(x: 0, y: 0), PDFPoint(x: 97, y: 47)]], lineWidth: 1)
        editor.place(at: PDFPoint(x: 590, y: 5), on: page)
        #expect(marks.last?.area == PDFArea(x: 440, y: 0, width: 160, height: 80))
        #expect(PDFSignature(points: [], lineWidth: 1) == nil)
    }

    @Test func oneMovementIsOneStep() throws {
        editor.tool = .rectangle
        editor.draw(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 100, y: 50), on: page)
        let start = try #require(marks.first)
        editor.select(start)
        for step in 1...5 {
            editor.moveSelection(to: start.area.moved(x: Double(step) * 10, y: 0), isFirstStep: step == 1)
        }
        #expect(marks.first?.area.x == 50 && editor.selection == marks.first)
        editor.undo()
        #expect(marks == [start] && editor.selection == start)
        editor.redo()
        #expect(marks.first?.area.x == 50)
        editor.duplicateSelection()
        #expect(marks.count == 2 && editor.selection == marks.last)
        editor.deleteSelection()
        #expect(marks.count == 1 && editor.selection == nil)
        editor.deleteSelection()
        editor.undo()
        editor.undo()
        editor.undo()
        editor.undo()
        #expect(marks.isEmpty && !editor.history.canUndo)
    }

    /// Something that was in the file before.
    @Test func changesMarksOfTheFile() {
        let origin = PDFMark.Origin(page: page, index: 2)
        let old = PDFMark(
            page: page, content: .highlight([PDFArea(x: 0, y: 0, width: 9, height: 9)]),
            area: PDFArea(x: 0, y: 0, width: 9, height: 9), color: .yellow, origin: origin
        )
        editor.select(old)
        editor.moveSelection(to: old.area.moved(x: 5, y: 5), isFirstStep: true)
        #expect(!editor.history.canUndo, "A highlight cannot leave its words")
        editor.setColor(.green)
        #expect(marks == [old.with(color: .green)] && editor.changes.removed == [origin])
        editor.undo()
        #expect(marks.isEmpty && editor.changes.removed.isEmpty && editor.selection?.id == old.id)
        editor.deleteSelection()
        #expect(marks.isEmpty && editor.changes.removed == [origin] && editor.selection == nil)
        editor.setColor(.red)
        editor.setSize(3)
        editor.tool = nil
        editor.setColor(.red)
        #expect(marks.isEmpty)
    }

    @Test func everyToolHasANameAndAPicture() {
        #expect(Set(PDFTool.allCases.map(\.title)).count == PDFTool.allCases.count)
        #expect(Set(PDFTool.allCases.map(\.symbol)).count == PDFTool.allCases.count)
        #expect(PDFTool.allCases.allSatisfy { !$0.hint.isEmpty })
        #expect(PDFTool.allCases.filter(\.hasStyle).count == PDFTool.allCases.count - 2)
        #expect(PDFTool.allCases.filter(\.hasLineWidth) == [.pen, .rectangle, .ellipse, .line, .arrow])
        #expect(PDFTool.allCases.filter(\.hasTextSize) == [.text])
        #expect(PDFTool.allCases.filter { $0.marksWords || $0.isDragged || $0.isPlaced }.count == 11)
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
