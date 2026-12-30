import OOXMLCore
@testable import SlideCore
import Testing

struct TextRangeTests {
    private let bold = XMLElement("a:rPr", ["b": "1"]), plain = XMLElement("a:rPr", ["lang": "tk-TM"])

    /// "Şertnama" bold, " 2027" plain, a break, "нейтралитет", and a second paragraph "중립".
    private var text: SlideTextEdit {
        SlideTextEdit(paragraphs: [
            .init(runs: [
                .init(text: "Şertnama", properties: bold), .init(text: " 2027", properties: plain),
                .init(text: "\n", properties: plain, kind: .line), .init(text: "нейтралитет", properties: plain),
            ], properties: XMLElement("a:pPr", ["algn": "ctr"])),
            .init(runs: [.init(text: "중립", properties: plain)], properties: nil),
        ])
    }

    @Test func oneLineOfLettersAndBack() {
        #expect(text.flat == "Şertnama 2027\u{2028}нейтралитет\n중립")
        let paragraph = text.paragraphs[0].properties
        let new = SlideTextEdit(pieces: [
            .init(text: "Şertnama", properties: bold, paragraph: paragraph),
            .init(text: " 2027\u{2028}нейтралитет\n", properties: plain, paragraph: paragraph),
            .init(text: "중립", properties: plain, paragraph: nil),
        ], paragraph: nil, end: plain)
        #expect(new.flat == text.flat)
        #expect(new.paragraphs[0].runs == text.paragraphs[0].runs && new.paragraphs[0].properties == paragraph)
        #expect(new.paragraphs.map { $0.end?.name } == ["a:endParaRPr", "a:endParaRPr"])
    }

    @Test func emptyTextKeepsItsParagraph() {
        let paragraph = XMLElement("a:pPr", ["algn": "r"])
        let empty = SlideTextEdit(pieces: [], paragraph: paragraph, end: bold)
        #expect(empty.paragraphs.count == 1 && empty.paragraphs[0].properties == paragraph)
        #expect(empty.paragraphs[0].end?["b"] == "1")
        let open = SlideTextEdit(
            pieces: [.init(text: "A\n", properties: bold, paragraph: nil)], paragraph: paragraph, end: nil
        )
        #expect(open.paragraphs.map(\.properties) == [nil, paragraph])
    }

    @Test func numbersStayNumbersUntilSomebodyWritesIntoThem() {
        let field = XMLElement("a:fld", ["type": "slidenum"], [XMLElement("a:t", [], [.text("7")])])
        func kind(_ text: String) -> SlideTextEdit.Run.Kind? {
            let piece = SlideTextEdit.Piece(text: text, properties: nil, field: field, paragraph: nil)
            return SlideTextEdit(pieces: [piece], paragraph: nil, end: nil).paragraphs[0].runs.first?.kind
        }
        #expect(kind("7") == .field(field) && kind("78") == .text)
    }

    @Test func lettersInTheMiddleGetAnotherLook() {
        var change = SlideRunChange()
        change.isItalic = true
        let runs = text.changing(5..<11, change).paragraphs[0].runs
        #expect(runs.map(\.text) == ["Şertn", "ama", " 20", "27", "\n", "нейтралитет"])
        #expect(runs.map { $0.properties?["i"] } == [nil, "1", "1", nil, nil, nil])
        #expect(runs[1].properties?["b"] == "1")
        // The whole first paragraph with its end.
        let all = text.changing(0..<26, change)
        #expect(all.paragraphs[0].runs.allSatisfy { $0.properties?["i"] == "1" })
        #expect(all.paragraphs[0].end?["i"] == "1" && all.paragraphs[1].runs[0].properties?["i"] == nil)
    }

    @Test func joinsNeighbours() {
        let parts = SlideTextEdit(paragraphs: [.init(runs: [
            .init(text: "Aş", properties: bold), .init(text: "", properties: plain),
            .init(text: "gabat", properties: bold),
        ], properties: nil)])
        #expect(parts.joined.paragraphs[0].runs.map(\.text) == ["Aşgabat"])
    }

    @Test(arguments: [(0..<0, [0]), (26..<26, [1]), (25..<25, [0]), (3..<27, [0, 1]), (0..<26, [0])])
    func paragraphsThatAreTouched(_ range: Range<Int>, _ touched: [Int]) {
        var change = SlideParagraphChange()
        change.levels = 1
        let new = text.changing(range, change)
        #expect(new.paragraphs.indices.filter { new.paragraphs[$0].properties?["lvl"] == "1" } == touched)
    }

    @Test func looksAndSizeOfTheLetters() throws {
        var deck = try TestDeck.deck(TestDeck.shape(5, 0, 0, 200, 100))
        let slide = deck.slides[0].id
        deck.setText(text, at: .shape(5), on: slide)
        let shown = try #require(deck.shownText(at: .shape(5), on: slide))
        #expect(shown.look(at: 3)?.run.isBold == true && shown.look(at: 12)?.run.isBold == false)
        #expect(shown.look(at: 12)?.paragraph.alignment == .center && shown.look(at: 27)?.paragraph.alignment == .left)
        #expect(shown.look(at: 500) != nil)

        deck.setFit(scale: 0.6, of: 5, on: slide)
        let small = try #require(TestDeck.reopened(deck, sample: "fit").shownText(at: .shape(5), on: slide))
        #expect(small.fit == .smaller(scale: 0.6, lines: 0.2))
        deck.setFit(scale: 1, of: 5, on: slide)
        #expect(deck.shownText(at: .shape(5), on: slide)?.fit == .smaller(scale: 1, lines: 0))
    }
}
