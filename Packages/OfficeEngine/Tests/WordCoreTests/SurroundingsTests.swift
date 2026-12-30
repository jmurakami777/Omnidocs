import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

/// What stands around rows, cells and paragraphs stays when somebody changes them.
struct SurroundingsTests {
    private static func cell(_ text: String) -> String { "<w:tc><w:p><w:r><w:t>\(text)</w:t></w:r></w:p></w:tc>" }

    /// Two rows in a content control, one in XML of somebody else, and a bookmark around all of them.
    private let rows = """
    <w:tbl><w:tblGrid><w:gridCol w:w="2000"/></w:tblGrid><w:bookmarkStart w:id="1" w:name="b"/>\
    <w:sdt><w:sdtPr><w:tag w:val="rows"/></w:sdtPr><w:sdtContent><w:tr>\(cell("A"))</w:tr>\
    <w:tr>\(cell("B"))</w:tr></w:sdtContent></w:sdt><w:bookmarkEnd w:id="1"/>\
    <w:customXml w:element="x"><w:customXmlPr/><w:tr>\(cell("C"))</w:tr></w:customXml></w:tbl><w:p/>
    """

    private func table(_ file: WordFile) throws -> WordTable {
        guard case .table(let table) = try #require(file.body.blocks.first) else { throw OfficeError.damaged }
        return table
    }

    private func texts(_ table: WordTable) -> [[String]] {
        table.rows.map { row in
            (row.cells ?? []).map { ($0.blocks ?? []).flatMap(\.paragraphs).map(\.text).joined(separator: "|") }
        }
    }

    private func changed(
        _ file: WordFile, sample: String? = nil, _ change: (inout WordTable) throws -> Void
    ) throws -> (texts: [[String]], xml: XMLElement) {
        var table = try table(file)
        try change(&table)
        let new = try TestWord.saved(file, sample: sample) { $0[0] = .table(table) }
        return (texts(try self.table(new)), try #require(new.body.root.descendants("w:tbl").first))
    }

    // MARK: Tables

    @Test func rowsStayInTheirContentControl() throws {
        let file = try TestWord.file(rows)
        #expect(texts(try table(file)) == [["A"], ["B"], ["C"]])
        let (texts, xml) = try changed(file) { table in
            table.rows[0].cells?[0].blocks = [.paragraph(WordParagraph("Täze"))]
            (table.rows[1].cells, table.rows[2].cells) = (nil, nil)
            table.rows.append(WordRow(cells: [WordCell(blocks: [.paragraph(WordParagraph("새 줄"))])]))
        }
        #expect(texts == [["Täze"], ["B"], ["C"], ["새 줄"]])
        let control = try #require(xml.first("w:sdt")), old = try #require(file.body.root.descendants("w:sdt").first)
        #expect(control.first("w:sdtPr") == old.first("w:sdtPr"))
        #expect(control.first("w:sdtContent")?.all("w:tr").count == 2)
        #expect(control.first("w:sdtContent")?.all("w:tr").last == old.first("w:sdtContent")?.all("w:tr").last)
        #expect(xml.first("w:customXml") == file.body.root.descendants("w:customXml").first)
        #expect(xml.all("w:tr").count == 1)
        #expect(xml.descendants("w:bookmarkStart").count == 1 && xml.descendants("w:bookmarkEnd").count == 1)
    }

    @Test func aNewRowBetweenTwoIsInside() throws {
        let (texts, xml) = try changed(try TestWord.file(rows), sample: "rows-in-control") { table in
            for index in table.rows.indices { table.rows[index].cells = nil }
            table.rows.insert(WordRow(cells: [WordCell(blocks: [.paragraph(WordParagraph("x"))])]), at: 1)
        }
        #expect(texts == [["A"], ["x"], ["B"], ["C"]])
        #expect(xml.descendants("w:sdtContent").first?.all("w:tr").count == 3 && xml.all("w:tr").isEmpty)
    }

    /// The same content control cannot stand in the file twice.
    @Test func aCopyOfARowIsOutside() throws {
        let (texts, xml) = try changed(try TestWord.file(rows)) { table in
            let first = WordRow(source: table.rows[0].source, cells: nil)
            table.rows = [first, WordRow(source: table.rows[2].source, cells: nil), first]
        }
        #expect(texts == [["A"], ["C"], ["A"]])
        #expect(xml.descendants("w:sdt").count == 1 && xml.descendants("w:customXml").count == 1)
        #expect(xml.all("w:tr").count == 1)
    }

    @Test func cellsStayInTheirContentControl() throws {
        let file = try TestWord.file("""
        <w:tbl><w:tblGrid><w:gridCol w:w="2000"/><w:gridCol w:w="2000"/></w:tblGrid><w:tr><w:sdt><w:sdtPr>\
        <w:tag w:val="name"/><w:showingPlcHdr/><w:dataBinding w:xpath="/a"/></w:sdtPr><w:sdtContent>\
        \(Self.cell("Click here"))</w:sdtContent></w:sdt>\(Self.cell("b"))</w:tr></w:tbl><w:p/>
        """)
        let old = try #require(file.body.root.descendants("w:sdt").first)
        let (other, untouched) = try changed(file) { table in
            table.rows[0].cells?[1].blocks = [.paragraph(WordParagraph("x"))]
            table.rows[0].cells?[0].blocks = nil
        }
        #expect(other == [["Click here", "x"]] && untouched.descendants("w:sdt") == [old])
        // Word would write its own words over the new ones, if it still knew where they come from.
        let (texts, xml) = try changed(file, sample: "cell-in-control") { table in
            table.rows[0].cells?[0].blocks = [.paragraph(WordParagraph("Aýna"))]
        }
        #expect(texts == [["Aýna", "b"]])
        #expect(xml.descendants("w:sdtPr").first?.elements.map(\.name) == ["w:tag"])
        #expect(xml.all("w:tr")[0].elements.map(\.name) == ["w:sdt", "w:tc"])
    }

    @Test func aTableWithoutRowsIsKept() throws {
        let file = try TestWord.file("<w:tbl><w:tblPr/><w:tblGrid/></w:tbl><w:p/>")
        guard case .kept = try #require(file.body.blocks.first) else {
            Issue.record("Nobody can change a table without rows")
            return
        }
        let new = try TestWord.saved(file) { $0.append(.paragraph(WordParagraph("x"))) }
        #expect(new.body.root.descendants("w:tbl") == file.body.root.descendants("w:tbl"))
    }

    // MARK: Paragraphs

    private let marked = """
    <w:p><w:r><w:t>one</w:t></w:r></w:p>\
    <w:p><w:bookmarkStart w:id="1" w:name="x"/><w:r><w:t>two</w:t></w:r><w:bookmarkEnd w:id="1"/></w:p>
    """

    /// The order in which these stand in the text. Empty when one of them is missing or there twice.
    private func order(_ parts: [String], in text: String) -> [String] {
        let places = parts.compactMap { part in
            text.components(separatedBy: part).count == 2 ? text.range(of: part).map { (part, $0.lowerBound) } : nil
        }
        return places.count == parts.count ? places.sorted { $0.1 < $1.1 }.map(\.0) : []
    }

    /// Somebody has deleted the end of the line.
    @Test func joinedParagraphsKeepTheirBookmarks() throws {
        let file = try TestWord.file(marked)
        let body = try TestWord.body(file) { blocks in
            guard case .paragraph(var first) = file.body.blocks[0], case .paragraph(let second) = file.body.blocks[1]
            else { return }
            first.inlines += second.inlines
            blocks = [.paragraph(first)]
        }
        let parts = ["one", "<w:bookmarkStart", "two", "<w:bookmarkEnd"]
        #expect(order(parts, in: body) == parts, "\(body)")
    }

    @Test func threeJoinedParagraphsKeepTheirBookmarks() throws {
        let file = try TestWord.file(marked + "<w:p><w:r><w:t>three</w:t></w:r></w:p>")
        let body = try TestWord.body(file) { blocks in
            let all = file.body.blocks.flatMap(\.paragraphs)
            guard var first = all.first else { return }
            first.inlines = all.flatMap(\.inlines)
            blocks = [.paragraph(first)]
        }
        let parts = ["one", "<w:bookmarkStart", "two", "<w:bookmarkEnd", "three"]
        #expect(order(parts, in: body) == parts, "\(body)")
    }

    @Test func deletedParagraphsLeaveOnlyHalves() throws {
        let file = try TestWord.file(marked)
        #expect(try !TestWord.body(file) { $0.removeLast() }.contains("bookmark"))
        // It ends in a paragraph that is still there.
        let long = try TestWord.file("""
        <w:p><w:bookmarkStart w:id="1" w:name="x"/><w:r><w:t>one</w:t></w:r></w:p>\
        <w:p><w:r><w:t>two</w:t></w:r><w:bookmarkEnd w:id="1"/></w:p>
        """)
        let body = try TestWord.body(long) { $0.removeFirst() }
        let parts = ["<w:bookmarkStart", "two", "<w:bookmarkEnd"]
        #expect(order(parts, in: body) == parts, "\(body)")
    }

    /// The next line of the contents begins with a link of its own.
    @Test func fieldsStayWholeInFrontOfOthers() throws {
        func code(_ kind: String) -> String { "<w:r><w:fldChar w:fldCharType=\"\(kind)\"/></w:r>" }
        func text(_ name: String, _ text: String) -> String { "<w:r><w:\(name)>\(text)</w:\(name)></w:r>" }
        let link = code("begin") + text("instrText", "HYPERLINK") + code("separate")
        let file = try TestWord.file(
            "<w:p>" + code("begin") + text("instrText", "TOC") + code("separate") + text("t", "one") + "</w:p>"
                + "<w:p>" + link + text("t", "two") + code("end") + "</w:p>"
                + "<w:p>" + code("end") + "</w:p>"
        )
        let body = try TestWord.body(file) { $0.removeFirst() }
        #expect(order(["TOC", "HYPERLINK", "two"], in: body) == ["TOC", "HYPERLINK", "two"], "\(body)")
        let rest = try TestWord.body(file) { $0.removeFirst(2) }
        #expect(!rest.contains("fldChar") && !rest.contains("instrText"), "\(rest)")
    }

    // MARK: Pictures

    @Test func oldPicturesChangeToo() {
        let image = XMLElement("v:imagedata", ["o:title": "Tug"])
        let old = XMLElement("w:pict", [:], [
            XMLElement("v:shape", ["style": "position:absolute;width:100pt;height:50pt"], [image]),
        ])
        let same = WordPicture(media: "", width: 100, height: 50, description: "Tug")
        #expect(PictureXML.changed(old, to: same) == old)
        let new = PictureXML.changed(old, to: WordPicture(media: "", width: 80, height: 40, description: "Baýdak"))
        let style = new.first("v:shape")?["style"] ?? ""
        #expect(style.hasPrefix("position:absolute") && new.first("v:shape")?["alt"] == "Baýdak")
        // Another shape beside it has its own size.
        let other = XMLElement("v:shape", ["style": "width:9pt;height:9pt"])
        let group = XMLElement("w:pict", [:], [XMLElement("v:group", [:], old.elements + [other])])
        #expect(PictureXML.changed(group, to: same) == group)
        #expect(VMLStyle.length("width", in: style) == 80 && VMLStyle.length("height", in: style) == 40)
        #expect(VMLStyle.length("width", in: "width:2in") == 144 && VMLStyle.length("width", in: "top:1pt") == 0)
    }
}
