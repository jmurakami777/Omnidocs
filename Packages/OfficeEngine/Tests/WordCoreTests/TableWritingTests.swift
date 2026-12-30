import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

struct TableWritingTests {
    /// Three columns. The last cell of the second row reaches into the third one.
    private let xml = """
    <w:tbl><w:tblPr><w:tblW w:w="6000" w:type="dxa"/></w:tblPr><w:tblGrid><w:gridCol w:w="2000"/>\
    <w:gridCol w:w="2000"/><w:gridCol w:w="2000"/></w:tblGrid>\
    <w:tr><w:trPr><w:tblHeader/></w:trPr><w:tc><w:tcPr><w:tcW w:w="4000" w:type="dxa"/><w:gridSpan w:val="2"/>\
    </w:tcPr><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc>\
    <w:tc><w:tcPr><w:tcW w:w="2000" w:type="dxa"/><w:shd w:val="clear" w:fill="DDDDDD"/></w:tcPr>\
    <w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr>\
    <w:tr><w:tc><w:p><w:r><w:t>C</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>D</w:t></w:r></w:p></w:tc>\
    <w:tc><w:tcPr><w:vMerge w:val="restart"/></w:tcPr><w:p><w:r><w:t>E</w:t></w:r></w:p></w:tc></w:tr>\
    <w:tr><w:tc><w:p><w:r><w:t>F</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>G</w:t></w:r></w:p></w:tc>\
    <w:tc><w:tcPr><w:vMerge/><w:noWrap/></w:tcPr><w:p/></w:tc></w:tr></w:tbl><w:p/>
    """

    private func table(_ file: WordFile) throws -> WordTable {
        try #require(file.body.blocks.compactMap { if case .table(let table) = $0 { table } else { nil } }.first)
    }

    /// Changes the table as the editor would: rows that are the same come back as a number.
    private func changed(
        _ file: WordFile, _ change: (inout WordTable) throws -> Void
    ) throws -> (WordTable, XMLElement) {
        let old = try table(file)
        var new = old
        try change(&new)
        let known = Dictionary(old.rows.map { ($0.source, $0) }) { first, _ in first }
        new.rows = new.rows.map { row in
            row.source != nil && known[row.source] == row ? WordRow(source: row.source, cells: nil) : row
        }
        let file = try TestWord.saved(file) { $0[0] = .table(new) }
        return (try table(file), try #require(file.body.root.descendants("w:tbl").first))
    }

    private func texts(_ table: WordTable) -> [[String]] {
        table.rows.map { row in
            (row.cells ?? []).map { ($0.blocks ?? []).flatMap(\.paragraphs).map(\.text).joined(separator: "|") }
        }
    }

    private func cell(_ text: String, columns: Int = 1, rows: Int = 1) -> WordCell {
        WordCell(columns: columns, rows: rows, blocks: [.paragraph(WordParagraph(text))])
    }

    @Test func readsMergedCells() throws {
        let table = try table(TestWord.file(xml))
        #expect(texts(table) == [["A", "B"], ["C", "D", "E"], ["F", "G"]])
        #expect(table.rows[0].cells?.map(\.columns) == [2, 1] && table.rows[1].cells?.map(\.rows) == [1, 1, 2])
        #expect(table.rows[0].cells?[0].widths == [100, 100])
    }

    @Test func insertsARow() throws {
        let file = try TestWord.file(xml)
        // In the middle of the cell that reaches over two rows, which now reaches over three.
        let (table, element) = try changed(file) { table in
            table.rows[1].cells?[2].rows = 3
            table.rows.insert(WordRow(cells: [cell("new 1"), cell("new 2")]), at: 2)
        }
        #expect(texts(table) == [["A", "B"], ["C", "D", "E"], ["new 1", "new 2"], ["F", "G"]])
        #expect(table.rows[1].cells?.map(\.rows) == [1, 1, 3])
        let rows = element.all("w:tr")
        // The last row has not been touched at all.
        #expect(rows[3] == file.body.root.descendants("w:tr")[2])
        #expect(rows[2].all("w:tc").map { $0.at("w:tcPr", "w:vMerge") != nil } == [false, false, true])
        #expect(rows[0].at("w:trPr", "w:tblHeader") != nil && rows[2].at("w:trPr", "w:tblHeader") == nil)
        #expect(element.first("w:tblGrid") == file.body.root.descendants("w:tblGrid").first)
    }

    @Test func insertsAColumn() throws {
        let file = try TestWord.file(xml)
        let (table, element) = try changed(file) { table in
            table.rows[0].cells?.append(cell("H"))
            table.rows[1].cells?.append(cell("I"))
            table.rows[2].cells?.append(cell("J"))
        }
        #expect(texts(table) == [["A", "B", "H"], ["C", "D", "E", "I"], ["F", "G", "J"]])
        #expect(table.rows[1].cells?.map(\.rows) == [1, 1, 2, 1])
        // The table stays as wide as it was.
        #expect(element.first("w:tblGrid")?.all("w:gridCol").map { $0["w:w"] } == ["1500", "1500", "1500", "1500"])
        #expect(element.at("w:tblPr", "w:tblW")?["w:w"] == "6000")
        // A new cell looks like its neighbour.
        let head = element.all("w:tr")[0].all("w:tc")
        #expect(head[2].at("w:tcPr", "w:shd")?["w:fill"] == "DDDDDD" && head[2].at("w:tcPr", "w:tcW")?["w:w"] == "1500")
        #expect(head[0].at("w:tcPr", "w:tcW")?["w:w"] == "3000")
        // The lower part of the cell over two rows is still the one from the file.
        #expect(element.all("w:tr")[2].all("w:tc")[2].at("w:tcPr", "w:noWrap") != nil)
    }

    @Test func deletesColumnsAndRows() throws {
        let file = try TestWord.file(xml)
        let (table, element) = try changed(file) { table in
            table.rows[0].cells?[0].columns = 1
            table.rows[0].cells?[0].widths = [100]
            table.rows[1].cells?.removeFirst()
            table.rows[2].cells?.removeFirst()
        }
        #expect(texts(table) == [["A", "B"], ["D", "E"], ["G"]])
        #expect(element.first("w:tblGrid")?.all("w:gridCol").count == 2)
        #expect(element.at("w:tblPr", "w:tblW")?["w:w"] == "4000")
        #expect(element.all("w:tr")[0].all("w:tc")[0].at("w:tcPr", "w:gridSpan") == nil)
        // The row where the tall cell begins has gone. The cell moves into the next one.
        let (shorter, rest) = try changed(file) { table in
            var tall = try #require(table.rows[1].cells?[2])
            tall.rows = 1
            table.rows[2].cells?.append(tall)
            table.rows.remove(at: 1)
        }
        #expect(texts(shorter) == [["A", "B"], ["F", "G", "E"]])
        #expect(rest.descendants("w:vMerge").isEmpty)
    }

    @Test func joinsAndSplitsCells() throws {
        let file = try TestWord.file(xml)
        let (joined, _) = try changed(file) { table in
            table.rows[1].cells = [cell("C|D|E", columns: 3, rows: 2)]
            table.rows[2].cells = []
        }
        #expect(texts(joined) == [["A", "B"], ["C|D|E"], []])
        #expect(joined.rows[1].cells?.map { [$0.columns, $0.rows] } == [[3, 2]])
        let (split, element) = try changed(file) { table in
            table.rows[1].cells?[2].rows = 1
            table.rows[2].cells?.append(cell(""))
        }
        #expect(texts(split) == [["A", "B"], ["C", "D", "E"], ["F", "G", ""]])
        #expect(element.descendants("w:vMerge").isEmpty)
        let (wider, _) = try changed(file) { table in
            table.rows[1].cells = [try #require(table.rows[1].cells?[0]), cell("D+E", columns: 2, rows: 2)]
            table.rows[2].cells?.removeLast()
        }
        #expect(wider.rows[1].cells?.map { [$0.columns, $0.rows] } == [[1, 1], [2, 2]])
        #expect(texts(wider)[2] == ["F"])
    }

    /// Two tall cells become one. The row below needs another form, although nobody has touched it.
    @Test func changesTheRowBelowAWiderCell() throws {
        let tall = #"<w:tc><w:tcPr><w:vMerge w:val="restart"/></w:tcPr><w:p/></w:tc>"#
        let rest = "<w:tc><w:tcPr><w:vMerge/></w:tcPr><w:p/></w:tc>"
        let last = "<w:tc><w:p><w:r><w:t>last</w:t></w:r></w:p></w:tc>"
        let file = try TestWord.file("""
        <w:tbl><w:tblGrid><w:gridCol w:w="1000"/><w:gridCol w:w="1000"/><w:gridCol w:w="1000"/></w:tblGrid>\
        <w:tr>\(tall)\(tall)\(last)</w:tr><w:tr>\(rest)\(rest)\(last)</w:tr></w:tbl><w:p/>
        """)
        let (table, element) = try changed(file) { table in
            table.rows[0].cells = [cell("one", columns: 2, rows: 2), try #require(table.rows[0].cells?.last)]
        }
        #expect(texts(table) == [["one", "last"], ["last"]])
        #expect(table.rows[0].cells?.map { [$0.columns, $0.rows] } == [[2, 2], [1, 1]])
        let cells = element.all("w:tr")[1].all("w:tc")
        #expect(cells.count == 2 && cells[0].at("w:tcPr", "w:gridSpan")?["w:val"] == "2")
        #expect(cells[1] == file.body.root.descendants("w:tc").last)
    }

    @Test func createsATable() throws {
        let file = try WordFile()
        let new = try TestWord.saved(file, sample: "new-table") { blocks in
            blocks = [.table(WordTable(rows: [
                WordRow(cells: [cell("Ady"), cell("Mukdary", columns: 2)]),
                WordRow(cells: [cell("1"), cell("2"), WordCell(blocks: [.table(WordTable(rows: [
                    WordRow(cells: [cell("in")]),
                ]))])]),
            ]))]
        }
        let table = try table(new)
        #expect(table.rows.map { $0.cells?.count } == [2, 3])
        #expect(table.rows[1].cells?.map(\.widths) == [[151.15], [151.15], [151.15]])
        let element = try #require(new.body.root.descendants("w:tbl").first)
        #expect(element.at("w:tblPr", "w:tblBorders")?.elements.count == 6)
        // Word refuses a cell that ends with a table.
        #expect(element.all("w:tr")[1].all("w:tc")[2].elements.last?.name == "w:p")
    }

    /// A row that begins further to the right than the others.
    @Test func keepsGapsAtTheSide() throws {
        let file = try TestWord.file("""
        <w:tbl><w:tblGrid><w:gridCol w:w="1000"/><w:gridCol w:w="1000"/></w:tblGrid><w:tr><w:trPr>\
        <w:gridBefore w:val="1"/><w:wBefore w:w="1000" w:type="dxa"/></w:trPr><w:tc><w:p/></w:tc></w:tr>\
        <w:tr><w:tc><w:p/></w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl><w:p/>
        """)
        let gap = try #require(try table(file).rows[0].cells)
        #expect(gap.map(\.isGap) == [true, false])
        let (same, element) = try changed(file) { table in
            table.rows[0].cells?[1].blocks = [.paragraph(WordParagraph("x"))]
        }
        #expect(texts(same) == [["", "x"], ["", ""]])
        #expect(element.all("w:tr")[0].first("w:trPr") == file.body.root.descendants("w:trPr").first)
        // Somebody has written into the gap. Then it is a cell.
        let (filled, new) = try changed(file) { table in
            table.rows[0].cells?[0].blocks = [.paragraph(WordParagraph("y"))]
        }
        #expect(texts(filled) == [["y", ""], ["", ""]] && filled.rows[0].cells?.map(\.isGap) == [false, false])
        #expect(new.descendants("w:gridBefore").isEmpty && new.descendants("w:wBefore").isEmpty)
    }

    @Test func changesAFileFromWord() throws {
        let file = try TestWord.rich()
        let place = try file.index("R2 C2")
        let new = try TestWord.saved(file, sample: "table") { blocks in
            guard case .table(var table) = file.body.blocks[place] else { return }
            table.rows.append(WordRow(cells: [cell("Täze"), cell("Новая"), cell("새 줄")]))
            table.rows[1].cells?[2].rows = 2
            for row in 0..<2 { table.rows[row] = WordRow(source: table.rows[row].source, cells: nil) }
            blocks[place] = .table(table)
        }
        guard case .table(let table) = new.body.blocks[place] else { throw OfficeError.damaged }
        #expect(texts(table) == [
            ["R1 C1|R1 C2", "R1 C3"], ["R2 C1", "R2 C2", "R2 C3|R3 C3"], ["R3 C1", "R3 C2"], ["Täze", "Новая", "새 줄"],
        ])
    }

    /// Some programs do not write how wide a column is.
    @Test func leavesUnknownWidthsAlone() throws {
        let file = try TestWord.file("""
        <w:tbl><w:tblPr><w:tblW w:w="5000" w:type="pct"/></w:tblPr><w:tblGrid/><w:tr><w:tc><w:tcPr>\
        <w:tcW w:w="30" w:type="pct"/></w:tcPr><w:p/></w:tc><w:tc><w:p/></w:tc></w:tr></w:tbl><w:p/>
        """)
        let (table, element) = try changed(file) { table in
            table.rows[0].cells?[0].blocks = [.paragraph(WordParagraph("x"))]
        }
        #expect(texts(table) == [["x", ""]])
        #expect(element.descendants("w:tcW").map { $0["w:type"] } == ["pct"])
        #expect(element.first("w:tblGrid")?.elements.isEmpty == true)
    }
}
