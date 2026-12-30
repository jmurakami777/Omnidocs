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
        (.space(before: 6, after: nil), "layout", #"[{"after":null,"before":6}]"#),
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
            "comments":[3],"table":{"canMerge":true,"canSplit":false},"selected":true,"undo":true,"redo":false}
            """
        let selection = try JSONDecoder().decode(WordSelection.self, from: Data(state.utf8))
        var expected = WordSelection()
        (expected.isBold, expected.isRange, expected.canUndo) = (true, true, true)
        (expected.size, expected.style, expected.alignment, expected.lineHeight) = (11, "Heading2", "center", 1.5)
        (expected.list, expected.comments) = (.number, [3])
        expected.table = WordSelection.Table(canMerge: true, canSplit: false)
        #expect(selection == expected)
    }

    @Test func aPictureKnowsItsSize() throws {
        let state = #"{"picture":{"media":"/word/media/image1.png","width":120.5,"height":80,"label":"Baýdak"}}"#
        let selection = try JSONDecoder().decode(WordSelection.self, from: Data(state.utf8))
        #expect(selection.picture == WordSelection.Picture(width: 120.5, height: 80, label: "Baýdak"))
        #expect(!selection.isBold && selection.table == nil)
    }

    @Test func aBrokenPageSaysWhy() {
        #expect(WordPageError.stopped.localizedDescription.contains("Open the file again"))
        #expect(WordPageError.failed("TypeError").localizedDescription.contains("TypeError"))
    }
}
