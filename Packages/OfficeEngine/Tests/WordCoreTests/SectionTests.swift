import Testing
@testable import OOXMLCore
@testable import WordCore

/// Where the sections of a text end, and which headers and footers they have.
struct SectionTests {
    /// Three sections. The second one has its own header, but the footer of the first one. The third one says nothing.
    private func file() throws -> WordFile {
        try TestWord.file("""
        <w:p><w:r><w:t>one</w:t></w:r></w:p>\
        <w:p><w:pPr><w:sectPr><w:headerReference w:type="default" r:id="a"/><w:footerReference r:id="b"/>\
        <w:pgSz w:w="9000" w:h="9000"/></w:sectPr></w:pPr></w:p>\
        <w:sdt><w:sdtContent><w:p><w:pPr><w:sectPr><w:headerReference w:type="default" r:id="c"/></w:sectPr></w:pPr>\
        <w:r><w:t>two</w:t></w:r></w:p></w:sdtContent></w:sdt>\
        <w:tbl><w:tr><w:tc><w:p><w:pPr><w:sectPr/></w:pPr></w:p></w:tc></w:tr></w:tbl>\
        <w:p><w:r><w:t>three</w:t></w:r></w:p>
        """)
    }

    @Test func knowsWhereSectionsEnd() throws {
        let file = try file()
        #expect(file.sections.count == 3)
        #expect(file.body.blocks.flatMap(\.paragraphs).map(\.section) == [nil, 0, 1, nil, nil])
        #expect(file.body.blocks.map { PageNode($0, file.body.sources).attrs?.section } == [nil, 0, nil, nil, nil])
        let written = try TestWord.saved(file) { $0 = file.body.blocks }
        #expect(written.sections == file.sections)
        #expect(written.body.blocks.flatMap(\.paragraphs).map(\.section) == [nil, 0, 1, nil, nil])
    }

    @Test func knowsWhichSectionsGoOnOnTheSamePage() throws {
        let file = try TestWord.file(#"<w:p><w:pPr><w:sectPr><w:type w:val="continuous"/></w:sectPr></w:pPr></w:p>"#)
        #expect(file.sections.map(\.isContinuous) == [true, false])
    }

    /// Backspace at the beginning of the empty paragraph that ends the section.
    @Test func theEndCanMoveToAnotherParagraph() throws {
        let file = try file()
        let body = try TestWord.body(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[0] else { return }
            paragraph.section = 0
            blocks.replaceSubrange(0...1, with: [.paragraph(paragraph)])
        }
        #expect(body.hasPrefix("""
        <w:p><w:pPr><w:sectPr><w:headerReference w:type="default" r:id="a"/><w:footerReference r:id="b"/>\
        <w:pgSz w:w="9000" w:h="9000"/></w:sectPr></w:pPr><w:r><w:t xml:space="preserve">one</w:t></w:r></w:p><w:sdt>
        """))
    }

    /// A section without a header of its own shows that of the section in front of it, even when that one is deleted.
    @Test func theNextSectionKeepsHeadersAndFooters() throws {
        let file = try file(), header = #"<w:headerReference w:type="default" r:id="c"/>"#
        let first = try TestWord.body(file) { $0.remove(at: 1) }
        #expect(first.contains(#"<w:sdtContent><w:p><w:pPr><w:sectPr><w:footerReference r:id="b"/>"# + header))
        #expect(!first.contains(#"r:id="a""#) && !first.contains("w:pgSz"))
        let both = try TestWord.body(file) { $0.removeSubrange(1...2) }
        #expect(both.hasSuffix(#"<w:sectPr><w:footerReference r:id="b"/>"# + header + "</w:sectPr></w:body>"))
        // Deleted inside of a paragraph that goes on.
        let joined = try TestWord.body(file) { blocks in
            guard case .paragraph(var paragraph) = file.body.blocks[1] else { return }
            paragraph.section = nil
            blocks[1] = .paragraph(paragraph)
        }
        #expect(joined.contains(#"</w:p><w:p/><w:sdt><w:sdtContent><w:p><w:pPr><w:sectPr><w:footerReference"#))
    }

    @Test func aCopyEndsNoSection() throws {
        let file = try file()
        for copy in [file.body.blocks[1], .same(1)] {
            let body = try TestWord.body(file) { $0 = [copy] + $0 + [copy] }
            #expect(body.ranges(of: "w:pgSz").count == 1 && body.ranges(of: #"r:id="a""#).count == 1)
        }
        let body = try TestWord.body(file) { $0.append(.same(2)) }
        #expect(body.ranges(of: #"r:id="c""#).count == 1)
        // Not in a cell, and not with a number that does not exist.
        let other = try TestWord.body(file) { blocks in
            let paragraph = WordBlock.paragraph(WordParagraph(section: 0))
            blocks[1] = .table(WordTable(rows: [WordRow(cells: [WordCell(blocks: [paragraph])])]))
            blocks.append(.paragraph(WordParagraph(section: 7)))
        }
        #expect(!other.contains("w:pgSz"))
    }

    @Test func wordCanReadIt() throws {
        let file = try TestWord.rich()
        let end = try #require(file.body.blocks.firstIndex { $0.paragraphs.contains { $0.section == 0 } })
        let one = try TestWord.saved(file, sample: "one-section") { $0.remove(at: end) }
        #expect(one.sections.count == 1 && one.sections[0].width == file.sections[1].width)
        let texts = { (file: WordFile) in file.sections.last?.margins.mapValues { file.margins[$0].text } }
        #expect(texts(one) == texts(file))
        let moved = try TestWord.saved(file, sample: "moved-section") { blocks in
            guard case .paragraph(var above) = file.body.blocks[end - 1] else { return }
            above.section = 0
            blocks.replaceSubrange(end - 1...end, with: [.paragraph(above)])
        }
        #expect(moved.sections == file.sections && moved.body.blocks.count == file.body.blocks.count - 1)
    }
}
