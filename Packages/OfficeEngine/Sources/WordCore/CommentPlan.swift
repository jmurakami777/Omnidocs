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
        of anchors: [WordSources.Anchor], in old: [WordUnit], for paragraphs: [WordParagraph],
        lost: ([WordUnit]) -> [WordSources.Anchor] = { _ in [] }
    ) -> [[WordSources.Anchor]] {
        var new: [WordUnit] = [], beginnings: [Int] = []
        for paragraph in paragraphs {
            if !beginnings.isEmpty { new.append(.newParagraph) }
            beginnings.append(new.count)
            new += paragraph.inlines.flatMap(\.units)
        }
        let start = commonStart(old, new)
        // What is the same at the beginning cannot also be the same at the end.
        let end = commonStart(old[start...].reversed(), new[start...].reversed())
        var places = Array(repeating: [WordSources.Anchor](), count: paragraphs.count)
        func add(_ anchor: WordSources.Anchor) {
            let index = beginnings.lastIndex { $0 <= anchor.offset } ?? 0
            places[index].append(
                WordSources.Anchor(offset: anchor.offset - beginnings[index], element: anchor.element)
            )
        }
        for anchor in anchors {
            let place = if anchor.offset <= start {
                anchor.offset
            } else if anchor.offset >= old.count - end {
                new.count - (old.count - anchor.offset)
            } else {
                // It was inside of what has been replaced. A beginning stays in front of it, an end behind it.
                anchor.element.name.hasSuffix("Start") ? start : new.count - end
            }
            add(WordSources.Anchor(offset: place, element: anchor.element))
        }
        lost(new).forEach(add)
        return places.map(sorted)
    }

    /// How many units are the same, counted from the beginning.
    private static func commonStart(_ first: [WordUnit], _ second: [WordUnit]) -> Int {
        zip(first, second).enumerated().first { $0.element.0 != $0.element.1 }?.offset
            ?? min(first.count, second.count)
    }

    /// Those in the same place keep their order.
    private static func sorted(_ anchors: [WordSources.Anchor]) -> [WordSources.Anchor] {
        let numbered = anchors.enumerated().sorted { left, right in
            if left.element.offset != right.element.offset { return left.element.offset < right.element.offset }
            return left.offset < right.offset
        }
        return numbered.map(\.element)
    }
}
