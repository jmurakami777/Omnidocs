import OOXMLCore

/// Turns the XML of the body, a header or a footer into content, and remembers every original element.
struct WordReader {
    let context: WordContext
    let styles: WordStyles
    private(set) var sources = WordSources()
    private var open: [Int] = []
    private var notes = 0
    private var isInTable = false

    init(context: WordContext, styles: WordStyles) {
        self.context = context
        self.styles = styles
    }

    /// - Parameter parent: `w:body`, `w:hdr` or `w:ftr`.
    mutating func read(_ parent: XMLElement) -> [WordBlock] {
        let (blocks, trailing) = blocks(in: parent)
        sources.trailing = trailing
        return blocks
    }

    private mutating func blocks(in parent: XMLElement) -> ([WordBlock], trailing: [XMLElement]) {
        var blocks: [WordBlock] = [], waiting: [XMLElement] = []
        for element in parent.elements {
            // The page setup of the last section belongs to the body as a whole.
            if ["w:sectPr", "w:tcPr", "w:sdtPr", "w:sdtEndPr", "w:proofErr"].contains(element.name) { continue }
            if element.name.hasSuffix("Start") || element.name.hasSuffix("End") {
                follow(comment: element)
                waiting.append(element)
                continue
            }
            let before = open, block = self.block(element)
            let source = switch block {
            case .paragraph(let paragraph): paragraph.source
            case .table(let table): table.source
            case .group(let source, _): Int?.some(source)
            case .kept(let kept): kept.source
            case .same: Int?.none
            }
            if let source {
                sources.blocks[source].leading = waiting
                if !waiting.isEmpty, case .paragraph(let paragraph) = block {
                    sources.blocks[source].units = paragraph.inlines.flatMap(\.units)
                }
                if case .kept = block { sources.blocks[source].comments.all = before }
            }
            waiting = []
            blocks.append(block)
        }
        return (blocks, waiting)
    }

    /// Between two paragraphs. The words of the comment are in the paragraphs.
    private mutating func follow(comment element: XMLElement) {
        guard let id = element.whole("w:id"), context.comments.contains(id) else { return }
        if element.name == "w:commentRangeStart" { open.append(id) }
        if element.name == "w:commentRangeEnd" { open.removeAll { $0 == id } }
    }

    private mutating func block(_ element: XMLElement) -> WordBlock {
        switch element.name {
        case "w:p": return .paragraph(paragraph(element))
        case "w:tbl":
            // The page cannot show a table without rows.
            if TablePart.parts("w:tr", in: element, owner: 0).isEmpty { return kept(element, .other) }
            return .table(table(element))
        case "w:sdt":
            // A table of contents is made by Word. Changing it by hand has no use.
            let gallery = element.at("w:sdtPr", "w:docPartObj", "w:docPartGallery")?["w:val"]
            if let content = element.first("w:sdtContent"), gallery != "Table of Contents" {
                let source = sources.add(element), first = sources.blocks.count, setups = sources.setups
                let (blocks, trailing) = blocks(in: content)
                if !blocks.isEmpty, trailing.isEmpty {
                    sources.blocks[source].comments = comments(from: first)
                    sources.close(source)
                    return .group(source: source, blocks: blocks)
                }
                sources.setups = setups
            }
            return kept(element, gallery == "Table of Contents" ? .contents : .control)
        default: return kept(element, .other)
        }
    }

    private mutating func kept(_ element: XMLElement, _ kind: WordKept.Kind) -> WordBlock {
        let source = sources.add(element)
        _ = sections(in: element, source)
        return .kept(WordKept(source: source, kind: kind, label: element.visibleText))
    }

    /// Remembers the page setups in a block. Gives the number of the last one.
    private mutating func sections(in element: XMLElement, _ source: Int) -> Int? {
        let setups = isInTable ? [] : element.setups
        sources.setups += setups.map { (block: source, element: $0) }
        return setups.isEmpty ? nil : sources.setups.count - 1
    }

    private mutating func paragraph(_ element: XMLElement) -> WordParagraph {
        let source = sources.add(element)
        var reader = InlineReader(context: context, sources: sources, open: open, notes: notes)
        reader.read(element)
        let properties = element.first("w:pPr")
        var layout = WordLayout(properties)
        layout.text = reader.look(ofEmpty: properties)
        sources = reader.sources
        sources.close(source)
        open = reader.open
        notes = reader.notes
        sources.blocks[source].comments = reader.comments
        sources.blocks[source].css = styles.css(ofDirect: properties)
        if !reader.anchors.isEmpty {
            sources.blocks[source].anchors = reader.anchors
            sources.blocks[source].units = reader.inlines.flatMap(\.units)
        }
        return WordParagraph(
            source: source, layout: layout, inlines: reader.inlines, section: sections(in: element, source)
        )
    }

    /// Of all blocks with this number or a higher one.
    private func comments(from first: Int) -> WordSources.Comments {
        sources.blocks[first...].reduce(into: WordSources.Comments()) { $0.add($1.comments) }
    }

    // MARK: Tables

    private mutating func table(_ element: XMLElement) -> WordTable {
        let source = sources.add(element), first = sources.blocks.count, isInner = isInTable
        isInTable = true
        defer { isInTable = isInner }
        let widths = element.first("w:tblGrid")?.all("w:gridCol").map { WordLength.points($0["w:w"]) ?? 0 } ?? []
        let look = styles.look(ofTable: element.first("w:tblPr"))
        var rows: [WordRow] = [], grid = TableGrid()
        for part in TablePart.parts("w:tr", in: element, owner: source) {
            let row = self.row(part.element, widths: widths, look: look, grid: &grid)
            if let number = row.source { sources.blocks[number].around = part.around }
            rows.append(row)
        }
        grid.apply(to: &rows)
        for row in rows {
            guard let source = row.source, let cells = row.cells else { continue }
            sources.blocks[source].cells = cells.map { cell in
                var empty = cell
                empty.blocks = nil
                return empty
            }
        }
        sources.blocks[source].css = look.css
        sources.blocks[source].comments = comments(from: first)
        sources.close(source)
        return WordTable(source: source, rows: rows)
    }

    private mutating func row(
        _ element: XMLElement, widths: [Double], look: TableLook, grid: inout TableGrid
    ) -> WordRow {
        let source = sources.add(element), first = sources.blocks.count
        var column = Self.gap("w:gridBefore", in: element)
        var cells = column > 0 ? [WordCell.gap(column)] : []
        grid.beginRow()
        for part in TablePart.parts("w:tc", in: element, owner: source) {
            let cell = part.element, properties = cell.first("w:tcPr")
            let span = min(max(1, properties?.first("w:gridSpan")?.whole("w:val") ?? 1), 63)
            let merge = properties?.first("w:vMerge").map { $0["w:val"] ?? "continue" }
            let range = column..<column + span
            column += span
            if merge == "continue", grid.extend(range) { continue }
            let number = sources.add(cell)
            grid.add(range, isOpen: merge == "restart", cell: cells.count)
            sources.blocks[number].css = look.css(ofCell: properties)
            sources.blocks[number].around = part.around
            let own = range.compactMap { widths.indices.contains($0) ? widths[$0] : nil }
            let blocks = blocks(in: cell).0
            sources.close(number)
            cells.append(WordCell(
                source: number, columns: span, widths: own.count == span ? own : [],
                blocks: blocks.isEmpty ? [.paragraph(WordParagraph())] : blocks
            ))
        }
        let rest = Self.gap("w:gridAfter", in: element)
        if rest > 0 { cells.append(.gap(rest)) }
        sources.blocks[source].comments = comments(from: first)
        sources.close(source)
        return WordRow(source: source, cells: cells)
    }

    private static func gap(_ name: String, in row: XMLElement) -> Int {
        min(max(0, row.at("w:trPr", name)?.whole("w:val") ?? 0), 62)
    }
}

extension WordCell {
    static func gap(_ columns: Int) -> WordCell {
        WordCell(columns: columns, isGap: true, blocks: [.paragraph(WordParagraph())])
    }

    /// The user may have written something into it.
    var isStillGap: Bool { isGap && (blocks == nil || blocks == [.paragraph(WordParagraph())]) }
}

/// Word writes a cell that reaches over several rows once in each row. The page wants it once, with a number.
private struct TableGrid {
    private struct Cell {
        let columns: Range<Int>
        let row: Int
        let index: Int
        var rows = 1
    }

    private var row = -1
    private var cells: [Cell] = []
    /// Those that can still go on, by their first column.
    private var open: [Int: Int] = [:]
    private var extended: Set<Int> = []

    mutating func beginRow() {
        open = open.filter { extended.contains($0.key) }
        extended = []
        row += 1
    }

    mutating func add(_ columns: Range<Int>, isOpen: Bool, cell index: Int) {
        cells.append(Cell(columns: columns, row: row, index: index))
        open[columns.lowerBound] = isOpen ? cells.count - 1 : nil
        if isOpen { extended.insert(columns.lowerBound) }
    }

    /// False when there is nothing above that goes on here. Then it is a cell like any other.
    mutating func extend(_ columns: Range<Int>) -> Bool {
        guard let number = open[columns.lowerBound], cells[number].columns == columns else { return false }
        cells[number].rows += 1
        extended.insert(columns.lowerBound)
        return true
    }

    func apply(to rows: inout [WordRow]) {
        for cell in cells where cell.rows > 1 { rows[cell.row].cells?[cell.index].rows = cell.rows }
    }
}
