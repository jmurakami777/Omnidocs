import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

struct WordFileTests {
    // MARK: Reading

    @Test func readsTextFromWord() throws {
        let file = try TestWord.rich()
        #expect(try file.paragraph("Şertnama taslamasy").layout.style == "Title")
        let first = try #require(file.body.blocks.compactMap { block in
            if case .paragraph(let paragraph) = block, paragraph.text == "1-nji bölüm" { paragraph } else { nil }
        }.first)
        #expect(file.styles[first.layout.style]?.name == "heading 1")
        let paragraph = try file.paragraph("Türkmençe mysal")
        func style(_ text: String) throws -> WordTextStyle {
            try #require(paragraph.inlines.first {
                if case .text(let part, _) = $0 { part.contains(text) } else { false }
            }).style
        }
        #expect(try style("Bold").isBold == true && style("ä, ç, ž, ň, ö, ş, ü, ý").isBold == nil)
        #expect(try style("italic").isItalic == true)
        #expect(try style("underlined").underline == "single")
        #expect(try style("struck").isStruck == true)
        #expect(try style("large and red").color == "FF0000" && style("large and red").size == 16)
        #expect(try style("marked").highlight == "yellow")
        #expect(try style("2").position == "superscript")
        // The year is a field. Word calculates it.
        #expect(paragraph.inlines.contains { if case .kept(let kept, _) = $0 { kept.kind == .field } else { false } })
        let wide = try file.paragraph("подъезд").layout
        #expect(wide.alignment == .justify && wide.lineHeight == 1.5)
        #expect(try file.paragraph("예시 문서입니다").layout.alignment == .center)
    }

    @Test func readsListsAndLinks() throws {
        let file = try TestWord.rich()
        let point = try file.paragraph("First point").layout, inside = try file.paragraph("inside").layout
        #expect(point.list != nil && point.list == inside.list)
        #expect((point.level ?? 0) == 0 && point.indent == nil && inside.indent == 54)
        let step = try file.paragraph("Step one").layout
        #expect(step.list != nil && step.list != point.list)
        let lists = file.numbering.lists(styles: file.styles)
        #expect(lists[try #require(point.list)]?.levels[0].format == "bullet")
        #expect(lists[try #require(point.list)]?.levels[0].text == "•")
        #expect(lists[try #require(step.list)]?.levels[0].text == "%1.")
        let link = try #require(try file.paragraph("A link").inlines.last { $0.style.link != nil })
        #expect(link.style.link?.address.hasPrefix("https://example.com") == true)
    }

    @Test func readsTables() throws {
        let file = try TestWord.rich()
        let tables = file.body.blocks.compactMap { if case .table(let table) = $0 { table } else { nil } }
        let table = try #require(tables.first)
        let cells = table.rows.map { ($0.cells ?? []).map { [$0.columns, $0.rows] } }
        #expect(cells == [[[2, 1], [1, 1]], [[1, 1], [1, 1], [1, 2]], [[1, 1], [1, 1]]])
        let texts = table.rows.map { row in
            (row.cells ?? []).map { ($0.blocks ?? []).flatMap(\.paragraphs).map(\.text).joined(separator: "|") }
        }
        #expect(texts == [["R1 C1|R1 C2", "R1 C3"], ["R2 C1", "R2 C2", "R2 C3|R3 C3"], ["R3 C1", "R3 C2"]])
        #expect(table.rows[1].cells?.allSatisfy { $0.widths.count == 1 && $0.widths[0] > 100 } == true)
    }

    @Test func readsWhatItOnlyShows() throws {
        let file = try TestWord.rich()
        let kinds = file.body.blocks.flatMap(\.paragraphs).flatMap(\.inlines).compactMap { inline in
            if case .kept(let kept, _) = inline { kept } else { nil }
        }
        #expect(kinds.contains(WordKept(source: kinds.first { $0.kind == .note }?.source, kind: .note, label: "1")))
        #expect(kinds.first { $0.kind == .control }?.label == "Aýna Öwezowa")
        #expect(kinds.first { $0.kind == .inserted }?.label.contains("Inserted later") == true)
        #expect(kinds.first { $0.kind == .deleted }?.label == " deleted")
        #expect(kinds.contains { $0.kind == .equation && $0.label.contains("x") })
        #expect(kinds.first { $0.kind == .shape }?.label.contains("A text box") == true)
        let pictures = file.body.blocks.flatMap(\.paragraphs).flatMap(\.inlines).compactMap { inline in
            if case .picture(let picture, _) = inline { picture } else { nil }
        }
        #expect(pictures.count == 1)
        let picture = try #require(pictures.first)
        #expect(picture.media == "/word/media/image1.png" && picture.width > 10)
        #expect(file.media(picture.media)?.type == "image/png")
        #expect(file.media("/word/document.xml") == nil)
    }

    @Test func readsCommentsAndPages() throws {
        let file = try TestWord.rich()
        #expect(file.comments.map(\.text) == ["Please check: Öwezow, Иванова, 홍길동"])
        #expect(file.comments.first?.author == "OmniDocs Test" && file.comments.first?.date != nil)
        #expect(file.body.rangedComments == Set(file.comments.map(\.id)))
        let marked = try file.paragraph("footnote and a comment").inlines
        #expect(marked.contains { !$0.style.comments.isEmpty })
        #expect(file.sections.count == 2)
        #expect(file.sections[0].width < file.sections[0].height && file.sections[1].width > file.sections[1].height)
        #expect(file.margins.contains { $0.kind.place == .header && $0.text == "Header: Şertnama" })
        #expect(file.sections[0].margins[WordMargin.Kind(.footer, .all)] != nil)
        #expect(!file.recordsChanges)
    }

    @Test func refusesOtherFiles() throws {
        var package = WordTemplates.document()
        package.set(XMLElement("w:styles"), for: PartName("/word/document.xml"))
        #expect(throws: OfficeError.otherFormat) { try WordFile(package) }
    }

    // MARK: Writing

    /// Nobody has changed anything: then the whole file stays as it is.
    @Test(arguments: ["rich", "empty"]) func changesNothingByItself(name: String) throws {
        let url = try TestWord.url(name), file = try WordFile(url), original = try OfficePackage(url)
        var edits = WordEdits()
        edits.body = file.body.unchanged
        let package = try file.changed(by: edits)
        #expect(package.names == original.names)
        for name in original.names where name.path != "/docProps/core.xml" {
            #expect(try package.data(of: name) == original.data(of: name), "\(name)")
        }
    }

    /// Everything has been changed: then the content is still the same.
    @Test func writesAllItReads() throws {
        let file = try TestWord.rich()
        var edits = WordEdits()
        edits.body = file.body.blocks
        for (id, story) in file.stories { edits.margins[id] = story.blocks }
        let new = try TestWord.saved(file, edits, sample: "all-new")
        #expect(new.body.visible == file.body.visible)
        #expect(new.margins == file.margins && new.sections == file.sections && new.comments == file.comments)
        for (id, story) in file.stories { #expect(new.stories[id]?.visible == story.visible) }
        // Things that nobody sees.
        for name in ["w:bookmarkStart", "w:bookmarkEnd", "w:fldChar", "w:instrText", "w:commentRangeStart",
                     "w:commentRangeEnd", "w:commentReference", "w:footnoteReference", "w:sectPr", "w:sdt"] {
            #expect(new.body.root.descendants(name).count == file.body.root.descendants(name).count, "\(name)")
        }
    }

    @Test func goesThroughThePageUnchanged() throws {
        let file = try TestWord.rich()
        let document = try JSONDecoder().decode(PageDocument.self, from: file.page())
        let sent = try JSONEncoder().encode(PageText(blocks: document.blocks))
        #expect(try WordFile.blocks(fromPage: sent) == file.body.blocks)
        #expect(document.looks.count == file.body.sources.looks.count)
        // The look of a link comes from a style of its own.
        #expect(document.looks.contains { $0.text.contains { $0.type == "underline" && $0.attrs?.value == "single" } })
        #expect(document.standard == "Normal" && document.papers.count == 2)
        #expect(document.lists["bullet"]?.levels.count == 9)
        #expect(throws: OfficeError.cannotWrite) { try WordFile.blocks(fromPage: Data("[]".utf8)) }
        #expect(throws: OfficeError.cannotWrite) {
            try WordFile.blocks(fromPage: Data(#"{"blocks":[{"type":"video"}]}"#.utf8))
        }
    }

    @Test func changesOnlyOneParagraph() throws {
        let file = try TestWord.rich(), place = try file.index("Step two")
        let new = try TestWord.saved(file, sample: "one-word") { blocks in
            var paragraph = try file.paragraph("Step two")
            paragraph.inlines = [.text("Ädim 2 – второй шаг – 둘째", WordTextStyle())]
            blocks[place] = .paragraph(paragraph)
        }
        #expect(try new.paragraph("Ädim 2").layout == file.paragraph("Step two").layout)
        let old = try #require(file.body.root.first("w:body")).elements
        let changed = try #require(new.body.root.first("w:body")).elements
        #expect(old.count == changed.count)
        #expect(zip(old, changed).filter { $0 != $1 }.count == 1)
        #expect(new.package.names == file.package.names)
    }
}

/// The same file is read by the tests of the editor page, so both sides understand each other.
struct PageSampleTests {
    @Test(arguments: ["rich", "empty"]) func writesWhatThePageReads(name: String) throws {
        let file = try WordFile(TestWord.url(name)), data = try file.page()
        if let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            try data.write(to: URL(fileURLWithPath: place).appendingPathComponent("word-page-\(name).json"))
        }
        let page = try JSONDecoder().decode(PageDocument.self, from: data)
        #expect(page.fonts["Times New Roman"] == #""Times New Roman","Times New Roman",serif"#)
        #expect(page.highlights["yellow"] == "#FFFF00" && page.styles.contains { $0.id == page.standard })
    }
}
