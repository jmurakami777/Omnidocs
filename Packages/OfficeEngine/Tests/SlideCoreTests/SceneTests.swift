#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore
import Testing
@testable import SlideCore

@Suite struct SceneTests {
    private func scene(_ deck: Deck) throws -> SlideScene {
        let id = deck.slides[0].id
        return try #require(deck.scene(of: id))
    }

    @Test func newPresentationHasATitle() throws {
        let scene = try scene(Deck(.office))
        #expect(scene.size == CGSize(width: 960, height: 540))
        #expect(scene.background == .color(.white))
        #expect(scene.items.count == 2)
        let title = scene.items[0]
        #expect(title.isEmptyPlaceholder && title.placeholder?.kind == .ctrTitle)
        #expect(title.placeholder?.prompt.text == "Click to add title")
        #expect(title.frame == SlideFrame(x: 120, y: 88, width: 720, height: 188))
        let paragraph = try #require(title.text?.paragraphs.first)
        #expect(paragraph.endLook.size == 60 && paragraph.endLook.font == "Calibri Light")
        #expect(paragraph.alignment == .center && paragraph.lineSpacing == .share(0.9))
        #expect(title.text?.anchor == .bottom)
    }

    @Test func textsInheritTheirLook() throws {
        var deck = Deck(.office)
        let slide = deck.addSlide(deck.layouts[1].id, at: 1)
        let body = try #require(deck.scene(of: slide)?.items.last?.id)
        let second = SlideParagraphChange.with { $0.levels = 1 }.applied(to: nil)
        deck.setText(SlideTextEdit(paragraphs: [
            .init(runs: [.init(text: "Türkmenistanyň daşary syýasaty", properties: nil)], properties: nil),
            .init(runs: [.init(text: "Нейтралитет", properties: nil)], properties: second),
        ]), at: .shape(body), on: slide)
        let text = try #require(deck.scene(of: slide)?.item(body)?.text)
        #expect(text.paragraphs.map { $0.runs.first?.look.size } == [28, 24])
        #expect(text.paragraphs.map(\.level) == [0, 1])
        #expect(text.paragraphs[0].bullet?.text == "•")
        #expect(text.paragraphs[1].margin == 54 && text.paragraphs[1].indent == -18)
        #expect(text.text == "Türkmenistanyň daşary syýasaty\nНейтралитет")
    }

    @Test func groupsTurnAndMirrorTheirShapes() throws {
        let child = TestDeck.shape(11, 0, 0, 50, 50)
        let deck = try TestDeck.deck("""
            <p:grpSp><p:nvGrpSpPr><p:cNvPr id="10" name="Group"/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr>\
            <a:xfrm rot="5400000" flipH="1"><a:off x="1270000" y="1270000"/><a:ext cx="2540000" cy="1270000"/>\
            <a:chOff x="0" y="0"/><a:chExt cx="1270000" cy="635000"/></a:xfrm></p:grpSpPr>\(child)</p:grpSp>
            """)
        let group = try #require(try scene(deck).item(10)), shape = try #require(try scene(deck).item(11))
        #expect(group.frame.size == CGSize(width: 200, height: 100))
        // Twice as large, on the other side, and turned around the middle of the group.
        #expect(abs(shape.frame.width - 100) < 0.01 && shape.frame.isMirrored && shape.frame.rotation == 90)
        #expect(abs(shape.frame.center.x - 200) < 0.01 && abs(shape.frame.center.y - 200) < 0.01)
    }

    @Test func colorsFollowTheTheme() throws {
        let look = "<a:solidFill><a:schemeClr val=\"accent1\"><a:lumMod val=\"50000\"/></a:schemeClr></a:solidFill>"
            + "<a:ln w=\"25400\"><a:solidFill><a:srgbClr val=\"FF0000\"><a:alpha val=\"50000\"/></a:srgbClr>"
            + "</a:solidFill><a:prstDash val=\"dash\"/><a:tailEnd type=\"triangle\"/></a:ln>"
        let deck = try TestDeck.deck(TestDeck.shape(5, 10, 10, 100, 100, look: look))
        let shape = try #require(try scene(deck).item(5))
        guard case .color(let color) = shape.fill else { Issue.record("No color"); return }
        #expect(color.rgb >> 16 < 0x44 && color.rgb & 0xFF < 0xC4)
        let line = try #require(shape.line)
        #expect(line.width == 2 && line.dash == .dash && line.end?.kind == .triangle && line.start == nil)
        #expect(line.color == SlideColor(0xFF0000, opacity: 0.5))
    }

    @Test func stylesOfTheThemeAreUsed() throws {
        var deck = try TestDeck.deck()
        let slide = deck.slides[0].id
        let id = deck.add(.shape("ellipse"), frame: SlideFrame(x: 0, y: 0, width: 50, height: 50), to: slide)
        let shape = try #require(try scene(deck).item(id))
        #expect(shape.fill == .color(SlideColor(0x4472C4)) && shape.line?.width == 1)
        #expect(shape.text?.paragraphs.first?.endLook.color == .white)
        #expect(shape.text?.anchor == .middle)
    }

    @Test func listsCountTheirNumbers() throws {
        func line(_ text: String, _ level: Int, _ list: String) -> String {
            "<a:p><a:pPr lvl=\"\(level)\">\(list)</a:pPr><a:r><a:t>\(text)</a:t></a:r></a:p>"
        }
        let numbers = "<a:buAutoNum type=\"arabicPeriod\"/>", letters = "<a:buAutoNum type=\"alphaLcParenR\"/>"
        let text = line("가", 0, numbers) + line("b", 1, letters) + line("c", 1, letters) + line("나", 0, numbers)
            + line("x", 0, "<a:buFont typeface=\"Wingdings\"/><a:buChar char=\"ü\"/>")
            + line("1", 0, "<a:buAutoNum type=\"romanUcPeriod\" startAt=\"4\"/>")
        let deck = try TestDeck.deck(TestDeck.shape(5, 0, 0, 300, 300, text: text))
        let bullets = try scene(deck).item(5)?.text?.paragraphs.map { $0.bullet?.text ?? "" }
        #expect(bullets == ["1.", "a)", "b)", "2.", "✓", "IV."])
    }

    @Test func numberOfTheSlideIsRight() throws {
        let field = "<a:p><a:fld id=\"{1}\" type=\"slidenum\"><a:rPr/><a:t>9</a:t></a:fld></a:p>"
        var deck = try TestDeck.deck(TestDeck.shape(5, 0, 0, 100, 20, text: field))
        #expect(try scene(deck).item(5)?.text?.text == "1")
        let slide = deck.slides[0].id
        _ = deck.addSlide(deck.layouts[0].id, at: 0)
        #expect(deck.scene(of: slide)?.item(5)?.text?.text == "2")
    }

    @Test func tablesUseTheirStyle() throws {
        let cell = { (text: String, more: String) in
            "<a:tc\(more)><a:txBody><a:bodyPr/><a:lstStyle/><a:p><a:r><a:t>\(text)</a:t></a:r></a:p></a:txBody>"
                + "<a:tcPr marL=\"0\"/></a:tc>"
        }
        let rows = "<a:tr h=\"254000\">\(cell("Ýyl", " gridSpan=\"2\""))\(cell("", " hMerge=\"1\""))</a:tr>"
            + "<a:tr h=\"254000\">\(cell("2025", ""))\(cell("42", ""))</a:tr>"
        var deck = try TestDeck.deck("""
            <p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="7" name="Table"/><p:cNvGraphicFramePr/><p:nvPr/>\
            </p:nvGraphicFramePr><p:xfrm><a:off x="0" y="0"/><a:ext cx="2540000" cy="508000"/></p:xfrm><a:graphic>\
            <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/table"><a:tbl>\
            <a:tblPr firstRow="1" bandRow="1"/><a:tblGrid><a:gridCol w="1270000"/><a:gridCol w="1270000"/></a:tblGrid>\
            \(rows)</a:tbl></a:graphicData></a:graphic></p:graphicFrame>
            """)
        guard case .table(let table)? = try scene(deck).item(7)?.content else { Issue.record("No table"); return }
        #expect(table.columns == [100, 100] && table.rows == [20, 20])
        #expect(table.cells[0][0].columns == 2 && table.cells[0][1].isCovered)
        #expect(table.cells[1][1].text.text == "42" && table.cells[1][1].text.insets.left == 0)
        let slide = deck.slides[0].id
        deck.setFrame(SlideFrame(x: 0, y: 0, width: 400, height: 40), of: 7, on: slide)
        deck.setText(
            SlideTextEdit(paragraphs: [.init(runs: [.init(text: "합계", properties: nil)], properties: nil)]),
            at: .cell(7, row: 1, column: 0), on: slide
        )
        guard case .table(let wide)? = try scene(deck).item(7)?.content else { Issue.record("No table"); return }
        #expect(wide.columns == [200, 200] && wide.cells[1][0].text.text == "합계")
        #expect(deck.text(at: .cell(7, row: 5, column: 0), on: slide) == nil)
    }
}

extension SlideParagraphChange {
    static func with(_ change: (inout SlideParagraphChange) -> Void) -> SlideParagraphChange {
        var new = SlideParagraphChange()
        change(&new)
        return new
    }
}
