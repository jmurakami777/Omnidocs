/// Decides in which block each comment begins and ends, after the user has moved, changed and deleted text.
struct CommentPlan {
    private var next = 0
    private var first: [Int: Int] = [:]
    private var last: [Int: Int] = [:]
    /// The comments that may be written anew.
    private let comments: Set<Int>
    private let sources: WordSources

    init(_ blocks: [WordBlock], comments: Set<Int>, sources: WordSources) {
        self.comments = comments
        self.sources = sources
        visit(blocks)
        next = 0
    }

    /// Goes through the blocks in the same order as the writer.
    private mutating func visit(_ blocks: [WordBlock]) {
        for block in blocks {
            switch block {
            case .same(let source): add(sources.blocks[source].comments.all)
            case .kept: add([])
            case .paragraph(let paragraph): add(paragraph.inlines.flatMap(\.style.comments))
            case .group(_, let blocks): visit(blocks)
            case .table(let table):
                for row in table.rows {
                    guard let cells = row.cells else {
                        add(row.source.map { sources.blocks[$0].comments.all } ?? [])
                        continue
                    }
                    for cell in cells {
                        if let blocks = cell.blocks {
                            visit(blocks)
                        } else {
                            add(cell.source.map { sources.blocks[$0].comments.all } ?? [])
                        }
                    }
                }
            }
        }
    }

    private mutating func add(_ ids: [Int]) {
        for id in ids where comments.contains(id) {
            if first[id] == nil { first[id] = next }
            last[id] = next
        }
        next += 1
    }

    /// What begins and ends in the next block.
    mutating func step() -> (starts: Set<Int>, ends: Set<Int>) {
        defer { next += 1 }
        return (Set(first.filter { $0.value == next }.keys), Set(last.filter { $0.value == next }.keys))
    }
}

/// Finds the new places for things without a width after the text around them has changed.
enum AnchorMap {
    /// - Parameter paragraphs: what one paragraph has become.
    /// - Returns: the anchors of each paragraph, counted from its beginning.
    static func places(
        of anchors: [WordSources.Anchor], in old: [WordUnit], for paragraphs: [WordParagraph]
    ) -> [[WordSources.Anchor]] {
        var new: [WordUnit] = [], beginnings: [Int] = []
        for paragraph in paragraphs {
            if !beginnings.isEmpty { new.append(.newParagraph) }
            beginnings.append(new.count)
            new += paragraph.inlines.flatMap(\.units)
        }
        let shorter = min(old.count, new.count)
        let start = (0..<shorter).first { old[$0] != new[$0] } ?? shorter
        let end = (0..<shorter - start).first { old[old.count - 1 - $0] != new[new.count - 1 - $0] } ?? shorter - start
        var places = Array(repeating: [WordSources.Anchor](), count: paragraphs.count)
        for anchor in anchors {
            let place = if anchor.offset <= start {
                anchor.offset
            } else if anchor.offset >= old.count - end {
                new.count - (old.count - anchor.offset)
            } else {
                // It was inside of what has been replaced. A beginning stays in front of it, an end behind it.
                anchor.element.name.hasSuffix("Start") ? start : new.count - end
            }
            let index = beginnings.lastIndex { $0 <= place } ?? 0
            places[index].append(WordSources.Anchor(offset: place - beginnings[index], element: anchor.element))
        }
        return places.map { $0.enumerated().sorted { ($0.element.offset, $0.offset) < ($1.element.offset, $1.offset) } }
            .map { $0.map(\.element) }
    }
}
