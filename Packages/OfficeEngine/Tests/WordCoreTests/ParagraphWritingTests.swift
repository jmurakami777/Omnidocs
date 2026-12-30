import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

struct ParagraphWritingTests {
    private func text(_ text: String, _ change: (inout WordTextStyle) -> Void = { _ in }) -> WordInline {
        var style = WordTextStyle()
        change(&style)
        return .text(text, style)
    }

    // MARK: Text

    @Test func writesTheLookOfText() throws {
        let file = try TestWord.file("")
        let body = try TestWord.body(file) { blocks in
            blocks = [.paragraph(WordParagraph(inlines: [
                text("a") { $0.isBold = true; $0.isItalic = false },
                text("b") { $0.underline = "double"; $0.isStruck = true; $0.position = "subscript" },
                text("c") { $0.color = "00AA00"; $0.highlight = "yellow"; $0.size = 13.5 },
                text("d") { $0.highlight = "#FFE599"; $0.font = "Malgun Gothic" },
            ]))]
        }
        #expect(body == """
        <w:p><w:r><w:rPr><w:b/><w:i w:val="0"/></w:rPr><w:t xml:space="preserve">a</w:t></w:r>\
        <w:r><w:rPr><w:strike/><w:u w:val="double"/><w:vertAlign w:val="subscript"/></w:rPr>\
        <w:t xml:space="preserve">b</w:t></w:r>\
        <w:r><w:rPr><w:color w:val="00AA00"/><w:sz w:val="27"/><w:highlight w:val="yellow"/></w:rPr>\
        <w:t xml:space="preserve">c</w:t></w:r>\
        <w:r><w:rPr><w:rFonts w:ascii="Malgun Gothic" w:hAnsi="Malgun Gothic" w:cs="Malgun Gothic" \
        w:eastAsia="Malgun Gothic"/><w:shd w:val="clear" w:color="auto" w:fill="FFE599"/></w:rPr>\
        <w:t xml:space="preserve">d</w:t></w:r></w:p>
        """)
    }

    /// Changes one thing. Everything else about the text stays, also what OmniDocs does not know.
    @Test func keepsUnknownProperties() throws {
        let file = try TestWord.file("""
        <w:p><w:r><w:rPr><w:rFonts w:ascii="Arial"/><w:b/><w:bCs/><w:spacing w:val="20"/><w:sz w:val="24"/>\
        <w:szCs w:val="24"/><w:lang w:val="tk-TM"/></w:rPr><w:t>Salam</w:t></w:r></w:p>
        """)
        let body = try TestWord.body(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[0] else { return }
            #expect(paragraph.inlines[0].style.look == 0)
            paragraph.inlines[0].style.isBold = nil
            paragraph.inlines[0].style.size = 10
            blocks[0] = .paragraph(paragraph)
        }
        #expect(body == """
        <w:p><w:r><w:rPr><w:rFonts w:ascii="Arial"/><w:spacing w:val="20"/><w:sz w:val="20"/><w:szCs w:val="20"/>\
        <w:lang w:val="tk-TM"/></w:rPr><w:t xml:space="preserve">Salam</w:t></w:r></w:p>
        """)
    }

    @Test func writesSpecialLetters() throws {
        let file = try TestWord.file("""
        <w:p><w:r><w:t> a </w:t><w:tab/><w:t xml:space="preserve"> b </w:t></w:r></w:p>
        """)
        #expect(file.body.blocks.flatMap(\.paragraphs).map(\.text) == ["a\t b "])
        let body = try TestWord.body(file) { blocks in
            blocks = [.paragraph(WordParagraph("a\u{2011}b\u{AD}c\nd<&>\u{1}")), .paragraph(WordParagraph())]
        }
        #expect(body == """
        <w:p><w:r><w:t xml:space="preserve">a</w:t><w:noBreakHyphen/><w:t xml:space="preserve">b</w:t>\
        <w:softHyphen/><w:t xml:space="preserve">c</w:t><w:br/><w:t xml:space="preserve">d&lt;&amp;&gt;</w:t></w:r>\
        </w:p><w:p/>
        """)
    }

    // MARK: Paragraphs

    @Test func writesTheLayoutOfParagraphs() throws {
        let file = try TestWord.file("""
        <w:p><w:pPr><w:keepNext/><w:spacing w:before="100" w:line="360" w:lineRule="exact"/>\
        <w:ind w:left="720" w:firstLineChars="200" w:hanging="360"/><w:jc w:val="both"/></w:pPr></w:p>
        """)
        guard case .paragraph(let paragraph) = file.body.blocks[0] else { throw OfficeError.damaged }
        let layout = paragraph.layout
        #expect(layout.before == 5 && layout.after == nil && layout.lineHeight == nil && layout.alignment == .justify)
        #expect(layout.indent == 36 && layout.firstLine == -18)
        let body = try TestWord.body(file) { blocks in
            var paragraph = paragraph
            paragraph.layout.after = 6
            paragraph.layout.lineHeight = 1.15
            paragraph.layout.firstLine = 35.45
            paragraph.layout.alignment = .center
            paragraph.layout.startsPage = true
            blocks[0] = .paragraph(paragraph)
        }
        #expect(body == """
        <w:p><w:pPr><w:keepNext/><w:pageBreakBefore/><w:spacing w:before="100" w:line="276" w:lineRule="auto" \
        w:after="120"/><w:ind w:left="720" w:firstLine="709"/><w:jc w:val="center"/></w:pPr></w:p>
        """)
    }

    /// One paragraph becomes two: the bookmark stays with its words, the end of the section at the end.
    @Test func splitsAParagraph() throws {
        let file = try TestWord.file("""
        <w:p w14:paraId="1A" w:rsidR="0B"><w:pPr><w:jc w:val="right"/><w:sectPr/></w:pPr>\
        <w:r><w:t xml:space="preserve">one </w:t></w:r><w:bookmarkStart w:id="4" w:name="two"/>\
        <w:r><w:t>two</w:t></w:r><w:bookmarkEnd w:id="4"/>\
        <w:r><w:t xml:space="preserve"> three</w:t></w:r></w:p>
        """)
        let body = try TestWord.body(file) { blocks in
            guard case .paragraph(var first) = file.body.blocks[0] else { return }
            var second = first
            first.section = nil
            first.inlines = [text("on")]
            second.inlines = [text("e two three")]
            blocks = [.paragraph(first), .paragraph(second)]
        }
        #expect(body == """
        <w:p w14:paraId="1A" w:rsidR="0B"><w:pPr><w:jc w:val="right"/></w:pPr>\
        <w:r><w:t xml:space="preserve">on</w:t></w:r></w:p>\
        <w:p w:rsidR="0B"><w:pPr><w:jc w:val="right"/><w:sectPr/></w:pPr>\
        <w:r><w:t xml:space="preserve">e </w:t></w:r><w:bookmarkStart w:id="4" w:name="two"/>\
        <w:r><w:t xml:space="preserve">two</w:t></w:r><w:bookmarkEnd w:id="4"/>\
        <w:r><w:t xml:space="preserve"> three</w:t></w:r></w:p>
        """)
        // Its words have been replaced. Then it stays around what stands there now.
        #expect(try TestWord.body(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[0] else { return }
            paragraph.inlines = [text("one 2 three")]
            blocks = [.paragraph(paragraph)]
        }.contains(#"name="two"/><w:r><w:t xml:space="preserve">2</w:t></w:r><w:bookmarkEnd"#))
    }

    /// A paragraph that appears twice is a copy the second time.
    @Test func copiesWithoutTheNumbersOfTheOriginal() throws {
        let file = try TestWord.rich()
        let new = try TestWord.saved(file, sample: "copies") { blocks in
            let all = file.body.blocks
            blocks += all.filter { if case .paragraph = $0 { true } else { false } }
        }
        for (name, attribute) in [("w:bookmarkStart", "w:id"), ("wp:docPr", "id"), ("w:footnoteReference", "w:id")] {
            let numbers = new.body.root.descendants(name).map { $0[attribute] }
            #expect(numbers.count == Set(numbers).count, "\(name)")
        }
        #expect(new.body.root.descendants("w:sectPr").count == file.body.root.descendants("w:sectPr").count)
        #expect(new.body.root.descendants("a:blip").count == 2)
    }

    /// Text that somebody writes into an empty paragraph looks like the end of that paragraph.
    @Test func keepsTheLookOfEmptyParagraphs() throws {
        let file = try TestWord.file("""
        <w:p><w:pPr><w:jc w:val="center"/><w:rPr><w:ins w:id="1" w:author="A"/><w:b/><w:sz w:val="28"/>\
        <w:lang w:val="ru-RU"/></w:rPr></w:pPr></w:p><w:p/>
        """)
        guard case .paragraph(var paragraph) = file.body.blocks[0],
              case .paragraph(let plain) = file.body.blocks[1] else { throw OfficeError.damaged }
        let look = try #require(paragraph.layout.text)
        #expect(look.isBold == true && look.size == 14 && look.look != nil && plain.layout.text == nil)
        paragraph.inlines = [.text("a", look)]
        let properties = #"<w:b/><w:sz w:val="28"/><w:lang w:val="ru-RU"/></w:rPr>"#
        #expect(try TestWord.body(file) { $0 = [.paragraph(paragraph)] } == """
        <w:p><w:pPr><w:jc w:val="center"/><w:rPr><w:ins w:id="1" w:author="A"/>\(properties)</w:pPr>\
        <w:r><w:rPr>\(properties)<w:t xml:space="preserve">a</w:t></w:r></w:p>
        """)
        var large = plain
        large.layout.text = WordTextStyle()
        large.layout.text?.size = 20
        #expect(try TestWord.body(file) { $0 = [.paragraph(large)] } == """
        <w:p><w:pPr><w:rPr><w:sz w:val="40"/></w:rPr></w:pPr></w:p>
        """)
        // Back to the style.
        paragraph.layout.text = WordTextStyle()
        paragraph.inlines = []
        #expect(try TestWord.body(file) { $0 = [.paragraph(paragraph)] } == """
        <w:p><w:pPr><w:jc w:val="center"/><w:rPr><w:ins w:id="1" w:author="A"/><w:lang w:val="ru-RU"/></w:rPr>\
        </w:pPr></w:p>
        """)
    }

    /// The beginning of a bookmark, or of the contents, has been deleted. Its end must go as well, unless some of
    /// the text is still there.
    @Test func removesLeftovers() throws {
        let file = try TestWord.rich()
        #expect(file.body.root.descendants("w:fldChar").count > 6)
        // The first line of the contents, and then all three.
        for (lines, sample) in [(1, "shorter-contents"), (3, "no-contents")] {
            let new = try TestWord.saved(file, sample: sample) { blocks in blocks.removeFirst(lines) }
            let codes = new.body.root.descendants("w:fldChar").map { $0["w:fldCharType"] }
            #expect(codes.count { $0 == "begin" } == codes.count { $0 == "end" })
            let texts = new.body.root.descendants("w:instrText").map(\.text)
            #expect(texts.count { $0.contains("TOC \\o") } == (lines == 1 ? 1 : 0))
            #expect(texts.count { $0.contains("PAGEREF") } == 3 - lines)
        }
        let broken = try TestWord.file("""
        <w:p><w:bookmarkStart w:id="1" w:name="a"/><w:r><w:t>a</w:t></w:r></w:p><w:p><w:bookmarkEnd w:id="1"/>\
        <w:bookmarkEnd w:id="2"/><w:r><w:t>b</w:t></w:r></w:p>
        """)
        // What was wrong before is not our business.
        #expect(try TestWord.body(broken) { $0.removeFirst() } == """
        <w:p><w:bookmarkEnd w:id="2"/><w:r><w:t>b</w:t></w:r></w:p>
        """)
    }

    // MARK: Links, headings, lists

    @Test func addsLinks() throws {
        let file = try TestWord.rich()
        let new = try TestWord.saved(file, sample: "links") { blocks in
            var link = WordTextStyle(), place = WordTextStyle()
            link.link = WordLink("https://example.org/?q=ä&b=1")
            place.link = WordLink("#place")
            blocks.append(.paragraph(WordParagraph(inlines: [
                .text("See ", WordTextStyle()), .text("this page", link), .text(" and ", WordTextStyle()),
                .text("this place", place),
            ])))
        }
        let links = try new.paragraph("this page").inlines.compactMap(\.style.link?.address)
        #expect(links == ["https://example.org/?q=%C3%A4&b=1", "#place"])
        #expect(new.body.relationships.all("hyperlink").contains { $0.isExternal && $0.target.hasSuffix("&b=1") })
    }

    @Test func addsHeadingsToAFileWithoutThem() throws {
        let file = try WordFile()
        let style = try #require(file.styles.named("heading 2"))
        #expect(style.isNew && file.styles.named("title")?.isNew == true)
        let new = try TestWord.saved(file, sample: "new-headings") { blocks in
            blocks = [
                .paragraph(WordParagraph("Türkmenistan", style: file.styles.named("title")?.id)),
                .paragraph(WordParagraph("Глава", style: style.id)), .paragraph(WordParagraph("본문입니다.")),
            ]
        }
        #expect(new.styles.named("heading 2")?.isNew == false && new.styles.named("heading 3")?.isNew == true)
        #expect(try new.paragraph("Глава").layout.style == style.id)
        #expect(new.styles.css(ofParagraph: style.id).text?.contains("font-size:14pt") == true)
    }

    @Test func addsLists() throws {
        let file = try TestWord.rich()
        let new = try TestWord.saved(file, sample: "lists") { blocks in
            func point(_ text: String, _ list: String, _ level: Int) -> WordBlock {
                var paragraph = WordParagraph(text)
                paragraph.layout.list = list
                paragraph.layout.level = level
                return .paragraph(paragraph)
            }
            blocks += [
                point("Birinji", "number-1", 0), point("Ikinji", "number-1", 1), point("•", "bullet-2", 0),
                point("Üçünji", "outline-3", 0), point("Dördünji", "outline-3", 1),
            ]
            var paragraph = try file.paragraph("First point")
            paragraph.layout.list = ""
            paragraph.layout.level = nil
            blocks[try file.index("First point")] = .paragraph(paragraph)
        }
        let lists = new.numbering.lists(styles: new.styles)
        let first = try new.paragraph("Birinji").layout, second = try new.paragraph("Ikinji").layout
        #expect(first.list == second.list && second.level == 1)
        #expect(lists[try #require(first.list)]?.levels[1].format == "lowerLetter")
        #expect(lists[try #require(first.list)]?.levels[0].indent == 36)
        #expect(lists[try #require(try new.paragraph("Dördünji").layout.list)]?.levels[1].text == "%1.%2.")
        #expect(try new.paragraph("First point").layout.list == "")
        // Word refuses the file when a list stands in front of a definition.
        let names = new.numbering.xml.elements.map(\.name)
        #expect(names.lastIndex(of: "w:abstractNum").map { $0 < names.firstIndex(of: "w:num") ?? 0 } == true)
    }
}
