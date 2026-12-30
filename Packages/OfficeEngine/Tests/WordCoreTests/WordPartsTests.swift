import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

struct WordPartsTests {
    // MARK: Comments

    private let commented = """
    <w:p><w:commentRangeStart w:id="0"/><w:r><w:t>one</w:t></w:r></w:p><w:p><w:r><w:t>two</w:t></w:r></w:p>\
    <w:p><w:r><w:t>three</w:t></w:r><w:commentRangeEnd w:id="0"/><w:r><w:commentReference w:id="0"/></w:r></w:p>
    """

    private func fileWithComments(_ body: String? = nil) throws -> WordFile {
        var package = try TestWord.file(body ?? commented).package
        let main = PartName("/word/document.xml"), part = PartName("/word/comments.xml")
        var references = try package.relationships(of: main)
        _ = references.add("comments", to: part)
        package.set(references, of: main)
        let comment = WordComment(id: 0, author: "Aýna", date: nil, text: "Barla")
        let styles = WordStyles(nil, theme: nil)
        package.set(
            WordTemplates.root("w:comments", isStrict: false, [comment.element(styles: styles)]), for: part,
            type: WordComment.type
        )
        return try WordFile(package)
    }

    @Test func keepsCommentsOverSeveralParagraphs() throws {
        let file = try fileWithComments()
        #expect(file.body.blocks.flatMap(\.paragraphs).map { $0.inlines[0].style.comments } == [[0], [0], [0]])
        // The paragraphs with its beginning and with its end have been deleted.
        #expect(try TestWord.body(file) { $0 = [$0[1]] } == """
        <w:p><w:commentRangeStart w:id="0"/><w:r><w:t>two</w:t></w:r><w:commentRangeEnd w:id="0"/>\
        <w:r><w:commentReference w:id="0"/></w:r></w:p>
        """)
        // Another order.
        #expect(try TestWord.body(file) { $0 = [$0[2], $0[0]] } == """
        <w:p><w:commentRangeStart w:id="0"/><w:r><w:t>three</w:t></w:r></w:p>\
        <w:p><w:r><w:t>one</w:t></w:r><w:commentRangeEnd w:id="0"/><w:r><w:commentReference w:id="0"/></w:r></w:p>
        """)
        // It belongs to a part of the first paragraph only.
        let body = try TestWord.body(file) { blocks in
            var some = WordTextStyle()
            some.comments = [0]
            blocks[0] = .paragraph(WordParagraph(source: 0, inlines: [
                .text("o", WordTextStyle()), .text("n", some), .text("e", WordTextStyle()),
            ]))
            blocks.removeLast(2)
        }
        #expect(body == """
        <w:p><w:r><w:t xml:space="preserve">o</w:t></w:r><w:commentRangeStart w:id="0"/>\
        <w:r><w:t xml:space="preserve">n</w:t></w:r><w:commentRangeEnd w:id="0"/>\
        <w:r><w:commentReference w:id="0"/></w:r><w:r><w:t xml:space="preserve">e</w:t></w:r></w:p>
        """)
    }

    /// It is about a place, not about words, so the page cannot mark anything.
    @Test func keepsCommentsWithoutWords() throws {
        let file = try fileWithComments("""
        <w:p><w:commentRangeStart w:id="0"/><w:commentRangeEnd w:id="0"/><w:r><w:commentReference w:id="0"/></w:r>\
        <w:r><w:t>a</w:t></w:r></w:p>
        """)
        #expect(file.body.rangedComments.isEmpty)
        let new = try TestWord.saved(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[0] else { return }
            paragraph.inlines = [.text("ab", WordTextStyle())]
            blocks = [.paragraph(paragraph)]
        }
        #expect(new.comments == file.comments && new.body.root.descendants("w:commentReference").count == 1)
    }

    /// Another part of the file knows by this number whether the comment is done.
    @Test func changedCommentsKeepTheirNumbers() throws {
        let old = try XMLElement(Data("""
        <w:comments xmlns:w="w" xmlns:w14="w14"><w:comment w:id="3" w:author="Aýna" w:initials="A.B.">\
        <w:p w14:paraId="1F"><w:r><w:t>Barla</w:t></w:r></w:p></w:comment></w:comments>
        """.utf8))
        var comment = try #require(old.first("w:comment").flatMap(WordComment.init))
        comment.text = "Barlandy\nдва"
        let new = WordComment.changing(
            old, to: [comment], styles: WordStyles(nil, theme: nil), isStrict: false
        ).first("w:comment")
        #expect(new?.all("w:p").map { $0["w14:paraId"] } == [nil, "1F"] && new?["w:initials"] == "A.B.")
        #expect(new.flatMap(WordComment.init) == comment)
    }

    @Test func addsAndRemovesComments() throws {
        let file = try TestWord.rich()
        var edits = WordEdits(), style = WordTextStyle()
        edits.comments = [WordComment(id: 7, author: "Мерет Аннаев", date: edits.date, text: "Birinji\nikinji < 3")]
        style.comments = [7]
        edits.body = file.body.unchanged + [.paragraph(WordParagraph(inlines: [.text("Bellik", style)]))]
        let new = try TestWord.saved(file, edits, sample: "comments")
        #expect(new.comments.map(\.text) == ["Birinji\nikinji < 3"] && new.comments[0].author == "Мерет Аннаев")
        #expect(abs(try #require(new.comments[0].date).timeIntervalSince(edits.date)) < 1)
        // The old one is gone from the text, although its paragraph was not changed.
        #expect(new.body.root.descendants("w:commentRangeStart").map { $0["w:id"] } == ["7"])
        #expect(new.body.root.descendants("w:commentReference").map { $0["w:id"] } == ["7"])
        #expect(new.body.rangedComments == [7])
        // Only the comment has been deleted, nothing else.
        edits.body = nil
        edits.comments = []
        let none = try TestWord.saved(file, edits)
        #expect(none.comments.isEmpty && none.body.root.descendants("w:commentRangeStart").isEmpty)
        #expect(none.body.blocks.count == file.body.blocks.count)
    }

    /// Otherwise nobody would find out what a comment is about.
    @Test func deletesCommentsWithTheirWords() throws {
        let file = try TestWord.rich(), place = try file.index("footnote and a comment")
        #expect(file.comments.count == 1)
        let shorter = try TestWord.saved(file, sample: "comment-deleted") { $0.remove(at: place) }
        #expect(shorter.comments.isEmpty)
        // What is only written down, but belongs to no words.
        var edits = WordEdits()
        edits.comments = file.comments + [WordComment(id: 9, author: "", date: nil, text: "lost")]
        #expect(try TestWord.saved(file, edits).comments == file.comments)
    }

    @Test func writesTheTimeOnTheWall() throws {
        let seoul = try #require(TimeZone(identifier: "Asia/Seoul")), date = Date(timeIntervalSince1970: 1_798_640_100)
        #expect(WordComment.written(date, in: seoul) == "2026-12-30T23:15:00Z")
        #expect(WordComment.read("2026-12-30T23:15:00Z", in: seoul) == date)
        #expect(WordComment.read("2026-12-30T23:15:00", in: seoul) == date)
        #expect(WordComment.read("yesterday", in: seoul) == nil)
    }

    /// One that begins between two paragraphs stays where it is.
    @Test func leavesOtherCommentsAlone() throws {
        let file = try TestWord.file("""
        <w:commentRangeStart w:id="0"/><w:p><w:r><w:t>a</w:t></w:r><w:commentRangeEnd w:id="0"/>\
        <w:r><w:commentReference w:id="0"/></w:r></w:p>
        """)
        var package = file.package
        let part = PartName("/word/comments.xml")
        var references = try package.relationships(of: PartName("/word/document.xml"))
        _ = references.add("comments", to: part)
        package.set(references, of: PartName("/word/document.xml"))
        package.set(
            WordTemplates.root("w:comments", isStrict: false, [XMLElement("w:comment", ["w:id": "0"])]), for: part,
            type: WordComment.type
        )
        let commented = try WordFile(package)
        #expect(commented.body.rangedComments.isEmpty)
        #expect(commented.body.blocks.flatMap(\.paragraphs)[0].inlines[0].style.comments == [0])
        let body = try TestWord.body(commented) { blocks in
            guard case .paragraph(var paragraph) = commented.body.blocks[0] else { return }
            paragraph.inlines = [.text("ab", paragraph.inlines[0].style)]
            blocks = [.paragraph(paragraph)]
        }
        #expect(body == """
        <w:commentRangeStart w:id="0"/><w:p><w:r><w:t xml:space="preserve">a</w:t></w:r>\
        <w:commentRangeEnd w:id="0"/><w:r><w:commentReference w:id="0"/></w:r>\
        <w:r><w:t xml:space="preserve">b</w:t></w:r></w:p>
        """)
    }

    // MARK: Headers and footers

    @Test func changesAHeader() throws {
        let file = try TestWord.rich()
        let header = try #require(file.margins.first { $0.text == "Header: Şertnama" })
        var edits = WordEdits()
        edits.margins[header.id] = [.paragraph(WordParagraph("Türkmenistanyň Ilçihanasy"))]
        let new = try TestWord.saved(file, edits, sample: "header")
        #expect(new.margins[header.id].text == "Türkmenistanyň Ilçihanasy")
        #expect(new.body.root == file.body.root)
        #expect(new.package.names == file.package.names)
        let page = try JSONDecoder().decode(PageDocument.self, from: new.page(margin: header.id))
        #expect(page.blocks.count == 1 && page.papers.count == 1)
    }

    @Test func addsAFooterWithThePageNumber() throws {
        let file = try WordFile()
        #expect(file.margins.map(\.kind) == [WordMargin.Kind(.header, .all), WordMargin.Kind(.footer, .all)])
        var edits = WordEdits(), paragraph = WordParagraph("– ")
        paragraph.layout.alignment = .center
        paragraph.inlines += [
            .kept(WordKept(kind: .pageNumber, label: "1"), WordTextStyle()), .text(" –", WordTextStyle()),
        ]
        edits.margins = [0: [.paragraph(WordParagraph())], 1: [.paragraph(paragraph)]]
        edits.body = [.paragraph(WordParagraph("Text"))]
        let new = try TestWord.saved(file, edits, sample: "footer")
        #expect(new.margins.first { $0.kind.place == .footer }?.text == "– 1 –")
        // An empty header is no header.
        #expect(!new.package.names.contains { $0.path.contains("header") })
        #expect(new.body.root.descendants("w:footerReference").count == 1)
        #expect(new.body.root.descendants("w:sectPr").first?.elements.first?.name == "w:footerReference")
    }

    @Test func recognizesPageNumbers() throws {
        func field(_ code: String) -> String {
            #"<w:fldSimple w:instr="\#(code)"><w:r><w:t>1</w:t></w:r></w:fldSimple>"#
        }
        let long = """
        <w:r><w:fldChar w:fldCharType="begin"/></w:r>\
        <w:r><w:instrText> numpages \\* MERGEFORMAT </w:instrText></w:r>\
        <w:r><w:fldChar w:fldCharType="separate"/></w:r><w:r><w:t>1</w:t></w:r>\
        <w:r><w:fldChar w:fldCharType="end"/></w:r>
        """
        func control(_ content: String) -> String { "<w:sdt><w:sdtContent>\(content)</w:sdtContent></w:sdt>" }
        let file = try TestWord.file("""
            <w:p>\(field(" PAGE "))\(long)\(field("DATE"))\(control(field("PAGE")))\(control(field("DATE")))\
            \(control("<w:r><w:t>12</w:t></w:r>"))</w:p>
            """)
        let kinds = file.body.blocks.flatMap(\.paragraphs).flatMap(\.inlines).compactMap { inline in
            if case .kept(let kept, _) = inline { kept.kind } else { nil }
        }
        #expect(kinds == [.pageNumber, .pageCount, .field, .pageNumber, .control, .control])
        // What nobody has changed is written as it was.
        let same = try TestWord.saved(file) { $0 = file.body.blocks }
        #expect(same.body.root == file.body.root)
    }

    @Test func knowsWhichHeadersAreEmpty() throws {
        let file = try TestWord.rich()
        let header = try #require(file.margins.first { $0.text == "Header: Şertnama" })
        #expect(file.isWritten(header.id) && !file.isWritten(99))
        let empty = try WordFile()
        #expect(!empty.isWritten(0) && !empty.isWritten(1))
    }

    // MARK: Pictures

    @Test func addsAPicture() throws {
        let file = try TestWord.rich()
        let data = try #require(file.media("/word/media/image1.png")).data
        var edits = WordEdits()
        edits.media = ["new-1": WordEdits.Media(data, kind: "png"), "unused": WordEdits.Media(data, kind: "png")]
        let picture = WordPicture(media: "new-1", width: 120, height: 60, description: "Möhür \"1\"")
        edits.body = file.body.unchanged + [
            .paragraph(WordParagraph(inlines: [.picture(picture, WordTextStyle())])),
        ]
        let new = try TestWord.saved(file, edits, sample: "picture")
        let pictures = new.body.blocks.flatMap(\.paragraphs).flatMap(\.inlines).compactMap { inline in
            if case .picture(let picture, _) = inline { picture } else { nil }
        }
        let added = try #require(pictures.last)
        #expect(pictures.count == 2 && added.width == 120 && added.height == 60)
        #expect(added.description == "Möhür \"1\"" && added.media == "/word/media/image2.png")
        #expect(new.media(added.media)?.data == data)
        #expect(!new.package.names.contains(PartName("/word/media/image3.png")))
    }

    @Test func changesTheSizeOfAPicture() throws {
        let file = try TestWord.rich()
        let place = try #require(file.body.blocks.firstIndex { block in
            block.paragraphs.contains { $0.inlines.contains { if case .picture = $0 { true } else { false } } }
        })
        let new = try TestWord.saved(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[place] else { return }
            paragraph.inlines = paragraph.inlines.map { inline in
                guard case .picture(var picture, let style) = inline else { return inline }
                picture.width = 200
                picture.height = 100
                picture.description = "Baýdak"
                return .picture(picture, style)
            }
            blocks[place] = .paragraph(paragraph)
        }
        let shape = try #require(new.body.root.descendants("pic:spPr").first)
        #expect(shape.at("a:xfrm", "a:ext")?["cx"] == "2540000")
        #expect(new.body.root.descendants("wp:extent").first?["cy"] == "1270000")
        #expect(new.body.root.descendants("wp:docPr").first?["descr"] == "Baýdak")
    }

    // MARK: The rest of the file

    @Test func writesWhoAndWhen() throws {
        let file = try TestWord.rich()
        var edits = WordEdits()
        edits.body = file.body.unchanged
        edits.author = "Aýna Öwezowa"
        edits.date = Date(timeIntervalSince1970: 1_798_000_000)
        let core = try #require(try file.changed(by: edits).xml(of: PartName("/docProps/core.xml")))
        #expect(core.first("dcterms:modified")?.text == "2026-12-23T04:26:40Z")
        #expect(core.first("cp:lastModifiedBy")?.text == "Aýna Öwezowa")
        #expect(core.first("dc:creator")?.text == "OmniDocs Test")
        // Without any change nothing is written.
        #expect(try file.changed(by: WordEdits()).data(of: PartName("/docProps/core.xml"))
            == file.package.data(of: PartName("/docProps/core.xml")))
    }

    /// The page can send any number. A wrong one must not end the app.
    @Test func survivesWrongNumbers() throws {
        let file = try TestWord.rich()
        var style = WordTextStyle()
        style.look = 999
        style.comments = [88]
        style.link = WordLink("https://example.com", source: 999)
        var edits = WordEdits()
        edits.body = [
            .paragraph(WordParagraph(source: 9999, inlines: [
                .text("Salam", style), .kept(WordKept(source: 9999, kind: .field, label: "x"), style),
                .picture(WordPicture(source: 9999, media: "?", width: 1, height: 1), style),
            ])),
            .table(WordTable(source: 0, rows: [WordRow(source: 0, cells: [WordCell(source: 0, blocks: [])])])),
            .table(WordTable(rows: [])),
        ]
        let new = try TestWord.saved(file, edits)
        #expect(new.body.blocks.flatMap(\.paragraphs).map(\.text).first == "Salam")
        let kept = WordKept(source: 9999, kind: .other, label: "")
        for block in [WordBlock.same(9999), .group(source: 0, blocks: []), .kept(kept)] {
            edits.body = [block]
            #expect(throws: OfficeError.cannotWrite) { try file.changed(by: edits) }
        }
        #expect(edits.body?.isEmpty == false)
    }
}
