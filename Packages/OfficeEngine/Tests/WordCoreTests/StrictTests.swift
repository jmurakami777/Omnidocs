import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

/// "strict.docx" is "rich.docx", saved by Word in its strict format: with units, and with "start" instead of "left".
struct StrictTests {
    @Test(arguments: [
        ("720", 36.0), ("36pt", 36), ("-18pt", -18), ("1in", 72), ("2.54cm", 72), ("25.4mm", 72), ("3pc", 36), ("0", 0),
    ]) func readsLengths(text: String, points: Double) throws {
        #expect(abs(try #require(WordLength.points(text)) - points) < 0.001)
    }

    @Test(arguments: ["", "pt", "wide", "1em", "nan", "infpt"]) func refusesOtherLengths(text: String) {
        #expect(WordLength.points(text) == nil)
    }

    @Test func looksLikeTheUsualFile() throws {
        let usual = try TestWord.rich(), strict = try WordFile(TestWord.url("strict"))
        #expect(strict.isStrict && !usual.isStrict)
        #expect(strict.sections == usual.sections && strict.sections[0].left == 72)
        let words = usual.body.blocks.flatMap(\.paragraphs), others = strict.body.blocks.flatMap(\.paragraphs)
        #expect(others.map(\.text) == words.map(\.text))
        for (one, other) in zip(words, others) {
            #expect(other.layout.indent == one.layout.indent && other.layout.firstLine == one.layout.firstLine)
            #expect(other.layout.before == one.layout.before && other.layout.after == one.layout.after)
            #expect(other.layout.lineHeight == one.layout.lineHeight && other.layout.alignment == one.layout.alignment)
        }
        func widths(_ file: WordFile) -> [Double] {
            file.body.blocks.flatMap { block in
                guard case .table(let table) = block else { return [Double]() }
                return table.rows.flatMap { ($0.cells ?? []).flatMap(\.widths) }
            }
        }
        #expect(widths(strict) == widths(usual) && !widths(strict).isEmpty)
        #expect(strict.styles.css(ofParagraph: "Title") == usual.styles.css(ofParagraph: "Title"))
    }

    @Test func staysStrict() throws {
        let file = try WordFile(TestWord.url("strict"))
        let new = try TestWord.saved(file, sample: "strict") { blocks in
            var moved = WordParagraph("Süýşürilen – сдвинуто – 옮긴")
            moved.layout.indent = 72
            moved.layout.firstLine = -18
            moved.layout.alignment = .right
            var point = WordParagraph("Täze sanaw")
            point.layout.list = "number-1"
            point.layout.level = 0
            let cells = ["bir", "два", "셋"].map { WordCell(blocks: [.paragraph(WordParagraph($0))]) }
            blocks += [.paragraph(moved), .paragraph(point), .table(WordTable(rows: [WordRow(cells: cells)]))]
            blocks.append(.paragraph(WordParagraph("Soňy")))
        }
        #expect(new.isStrict)
        let layout = try new.paragraph("Süýşürilen").layout
        #expect(layout.indent == 72 && layout.firstLine == -18 && layout.alignment == .right)
        for root in [new.body.root, new.numbering.xml] {
            #expect(root.descendants("w:ind").allSatisfy { $0["w:left"] == nil && $0["w:right"] == nil })
            #expect(root.descendants("w:jc").allSatisfy { !["left", "right"].contains($0["w:val"] ?? "") })
            #expect(root.descendants("w:lvlJc").allSatisfy { $0["w:val"] != "left" })
            #expect(root.descendants("w:tblLook").allSatisfy { $0["w:val"] == nil })
        }
        // The edges of the page have the same names in both formats.
        #expect(new.sections == file.sections)
    }

    /// Some lists only say that they look like a style.
    @Test func followsListStyles() throws {
        let names = "xmlns:w=\"http://schemas.openxmlformats.org/wordprocessingml/2006/main\""
        let numbering = try XMLElement(Data("""
        <w:numbering \(names)>\
        <w:abstractNum w:abstractNumId="0"><w:styleLink w:val="Own"/><w:lvl w:ilvl="0"><w:start w:val="3"/>\
        <w:numFmt w:val="upperRoman"/><w:lvlText w:val="%1)"/></w:lvl></w:abstractNum>\
        <w:abstractNum w:abstractNumId="1"><w:numStyleLink w:val="Own"/></w:abstractNum>\
        <w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num><w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>\
        </w:numbering>
        """.utf8))
        let styles = try XMLElement(Data("""
        <w:styles \(names)><w:style w:type="numbering" w:styleId="Own"><w:name w:val="Own"/><w:pPr><w:numPr>\
        <w:numId w:val="1"/></w:numPr></w:pPr></w:style></w:styles>
        """.utf8))
        let lists = WordNumbering(numbering).lists(styles: WordStyles(styles, theme: nil))
        let list = try #require(lists["2"])
        #expect(list.levels.first?.format == "upperRoman" && list.levels.first?.text == "%1)")
        #expect(list.levels.first?.start == 3 && list.group == lists["1"]?.group)
    }
}
