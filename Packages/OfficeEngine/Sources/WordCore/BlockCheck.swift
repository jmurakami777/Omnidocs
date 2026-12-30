/// The page sends numbers of original elements. A wrong one must not end the app, and must never lose a text
/// without a word.
extension WordStory {
    /// The text as it was.
    var unchanged: [WordBlock] {
        blocks.compactMap { block in
            switch block {
            case .paragraph(let paragraph): paragraph.source.map(WordBlock.same)
            case .table(let table): table.source.map(WordBlock.same)
            case .group(let source, _): .same(source)
            case .kept(let kept): kept.source.map(WordBlock.same)
            case .same: block
            }
        }
    }

    /// Nil when something is missing that cannot be written without its original.
    func checked(_ blocks: [WordBlock]) -> [WordBlock]? {
        var new: [WordBlock] = []
        for block in blocks {
            guard let block = checked(block) else { return nil }
            new.append(block)
        }
        return new
    }

    private func isKnown(_ source: Int?, _ names: Set<String>) -> Bool {
        source.map { sources.blocks.indices.contains($0) && names.contains(sources.blocks[$0].element.name) } ?? false
    }

    private func checked(_ block: WordBlock) -> WordBlock? {
        switch block {
        case .same(let source): return sources.blocks.indices.contains(source) ? block : nil
        case .kept(let kept):
            guard let source = kept.source else { return block }
            return sources.blocks.indices.contains(source) ? block : nil
        case .group(let source, let blocks):
            return isKnown(source, ["w:sdt"]) ? checked(blocks).map { .group(source: source, blocks: $0) } : nil
        case .paragraph(let paragraph): return .paragraph(checked(paragraph))
        case .table(var table):
            if !isKnown(table.source, ["w:tbl"]) { table.source = nil }
            var rows: [WordRow] = []
            for row in table.rows {
                guard let row = checked(row) else { return nil }
                rows.append(row)
            }
            table.rows = rows
            return rows.isEmpty ? .paragraph(WordParagraph()) : .table(table)
        }
    }

    private func checked(_ row: WordRow) -> WordRow? {
        var row = row
        guard let cells = row.cells else { return isKnown(row.source, ["w:tr"]) ? row : nil }
        if !isKnown(row.source, ["w:tr"]) { row.source = nil }
        var new: [WordCell] = []
        for var cell in cells {
            if !isKnown(cell.source, ["w:tc"]) {
                guard cell.blocks != nil else { return nil }
                cell.source = nil
            }
            if let blocks = cell.blocks {
                guard let blocks = checked(blocks) else { return nil }
                cell.blocks = blocks.map(\.withoutSection)
            }
            cell.columns = min(cell.columns, 63)
            new.append(cell)
        }
        row.cells = new
        return row
    }

    private func checked(_ paragraph: WordParagraph) -> WordParagraph {
        var paragraph = paragraph
        if !isKnown(paragraph.source, ["w:p"]) { paragraph.source = nil }
        if paragraph.layout.text?.look.map(sources.looks.indices.contains) == false {
            paragraph.layout.text?.look = nil
        }
        paragraph.inlines = paragraph.inlines.compactMap { inline in
            var inline = inline
            if inline.style.look.map(sources.looks.indices.contains) == false { inline.style.look = nil }
            if inline.style.link?.source.map(sources.links.indices.contains) == false {
                inline.style.link?.source = nil
            }
            switch inline {
            case .kept(let kept, _):
                let isThere = kept.source.map(sources.inlines.indices.contains) ?? (kept.kind == .pageNumber)
                return isThere ? inline : nil
            case .picture(var picture, let style):
                if picture.source.map(sources.inlines.indices.contains) == false { picture.source = nil }
                return .picture(picture, style)
            case .text, .pause: return inline
            }
        }
        return paragraph
    }
}

extension WordBlock {
    /// Only text between tables has pages of its own.
    fileprivate var withoutSection: WordBlock {
        guard case .paragraph(var paragraph) = self else { return self }
        paragraph.section = nil
        return .paragraph(paragraph)
    }

    /// For a text that has no originals yet.
    var withoutSources: WordBlock {
        switch self {
        case .paragraph(var paragraph):
            paragraph.source = nil
            paragraph.section = nil
            paragraph.layout.text?.look = nil
            paragraph.inlines = paragraph.inlines.map { inline in
                var inline = inline
                inline.style.look = nil
                inline.style.link?.source = nil
                inline.style.comments = []
                return inline
            }
            return .paragraph(paragraph)
        case .table(let table):
            return .table(WordTable(rows: table.rows.map { row in
                WordRow(cells: (row.cells ?? []).map { cell in
                    var cell = cell
                    cell.source = nil
                    cell.blocks = (cell.blocks ?? []).map(\.withoutSources)
                    return cell
                })
            }))
        case .group, .kept, .same: return .paragraph(WordParagraph())
        }
    }
}
