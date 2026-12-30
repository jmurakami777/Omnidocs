import Foundation
import Testing
@testable import OmniDocs

/// What the app and the editor page tell each other. The other side is in `App/Resources/Editor/editor.js`.
struct WordCommandTests {
    private func values(_ command: WordCommand) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: try encoder.encode(command.values), as: UTF8.self)
    }

    @Test(arguments: [
        (WordCommand.toggle(.strike), "toggle", #"["strike"]"#),
        (.toggle(.subscript), "position", #"["subscript"]"#),
        (.size(12.5), "size", "[12.5]"),
        (.size(nil), "size", "[null]"),
        (.highlight(nil), "highlight", "[null]"),
        (.clear, "clear", "[]"),
        (.align(.justify), "layout", #"[{"align":"justify"}]"#),
        (.spaceAbove(6), "layout", #"[{"before":6}]"#), (.spaceBelow(0), "layout", #"[{"after":0}]"#),
        (.table(rows: 2, columns: 3), "table", "[2,3]"),
        (.link("https://example.com", text: "Türkmençe"), "link", #"["https:\/\/example.com","Türkmençe"]"#),
        (.addComment(7), "addComment", "[7]"),
    ])
    func namesWhatThePageKnows(command: WordCommand, name: String, values expected: String) throws {
        #expect(command.name == name)
        #expect(try values(command) == expected)
    }

    @Test func readsWhatTheButtonsShow() throws {
        let state = """
            {"bold":true,"italic":false,"size":11,"style":"Heading2","align":"center","line":1.5,"list":"number",
            "comments":[3],"table":{"canMerge":true,"canMergeRight":false,"canMergeDown":true,"canSplit":false},
            "selected":true,"comment":true,"undo":true,"redo":false}
            """
        let selection = try JSONDecoder().decode(WordSelection.self, from: Data(state.utf8))
        var expected = WordSelection()
        (expected.isBold, expected.isRange, expected.canUndo, expected.canComment) = (true, true, true, true)
        (expected.size, expected.style, expected.alignment, expected.lineHeight) = (11, "Heading2", "center", 1.5)
        (expected.list, expected.comments) = (.number, [3])
        expected.table = WordSelection.Table(canMerge: true, canMergeDown: true)
        #expect(selection == expected)
    }

    @Test func aPictureKnowsItsSize() throws {
        let state = #"{"picture":{"media":"/word/media/image1.png","width":120.5,"height":80,"label":"Baýdak"}}"#
        let selection = try JSONDecoder().decode(WordSelection.self, from: Data(state.utf8))
        #expect(selection.picture == WordSelection.Picture(width: 120.5, height: 80, label: "Baýdak"))
        #expect(!selection.isBold && selection.table == nil)
    }

    /// A name that the page does not know would make a button that does nothing.
    @Test func thePageKnowsAllNames() throws {
        var folder = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { folder.deleteLastPathComponent() }
        let page = try String(contentsOf: folder.appendingPathComponent("Resources/Editor/editor.js"), encoding: .utf8)
        let list = page.components(separatedBy: "const runnable = {").last?.components(separatedBy: "};").first
        let names = try #require(list)
        let commands: [WordCommand] = [
            .toggle(.bold), .toggle(.superscript), .font(nil), .size(nil), .color(nil), .highlight(nil), .clear,
            .style(""), .lineHeight(1), .indent(1), .list(.bullet), .newPage, .pageNumber, .table(rows: 1, columns: 1),
            .picture("", width: 1, height: 1), .pictureSize(width: 1, height: 1), .pictureLabel(""), .link(""),
            .addComment(1), .removeComment(1), .showComment(1), .addRowAbove, .addRowBelow, .addColumnLeft,
            .addColumnRight, .deleteRow, .deleteColumn, .deleteTable, .mergeCells, .mergeRight, .mergeDown, .splitCell,
            .undo, .redo, .selectAll, .deleteSelection, .replace(with: ""), .replaceAll(with: ""),
        ]
        for command in commands { #expect(names.contains("\n  \(command.name):"), "\(command.name)") }
    }

    @Test func aBrokenPageSaysWhy() {
        #expect(WordPageError.stopped.localizedDescription.contains("Open the file again"))
        #expect(WordPageError.failed("TypeError").localizedDescription.contains("TypeError"))
    }
}
