import OOXMLCore

/// Paragraphs that the new text does not have any more: deleted, or joined with the one in front of them. The
/// bookmarks and codes of fields in them go to a neighbour. Otherwise a table of contents could lose its places.
struct LostParagraphs {
    private let present: Set<Int>
    private let blocks: [WordSources.Block]
    /// The numbers at which a table, a cell or a content control is over.
    private let ends: Set<Int>

    init(_ new: [WordBlock], sources: WordSources) {
        blocks = sources.blocks
        ends = Set(blocks.filter { $0.element.name != "w:p" }.map(\.inside.upperBound))
        var present: Set<Int> = []
        Self.visit(new, sources, &present)
        self.present = present
    }

    private static func visit(_ blocks: [WordBlock], _ sources: WordSources, _ present: inout Set<Int>) {
        func add(_ source: Int?, isWhole: Bool) {
            guard let source, sources.blocks.indices.contains(source) else { return }
            present.insert(source)
            if isWhole { present.formUnion(sources.blocks[source].inside) }
        }
        for block in blocks {
            switch block {
            case .same(let source): add(source, isWhole: true)
            case .kept(let kept): add(kept.source, isWhole: true)
            case .paragraph(let paragraph): add(paragraph.source, isWhole: false)
            case .group(let source, let blocks):
                add(source, isWhole: false)
                visit(blocks, sources, &present)
            case .table(let table):
                add(table.source, isWhole: false)
                for row in table.rows {
                    add(row.source, isWhole: row.cells == nil)
                    for cell in row.cells ?? [] {
                        add(cell.source, isWhole: cell.blocks == nil)
                        visit(cell.blocks ?? [], sources, &present)
                    }
                }
            }
        }
    }

    private func isLost(_ number: Int) -> Bool {
        blocks.indices.contains(number) && blocks[number].element.name == "w:p" && !present.contains(number)
    }

    /// Those that stood right behind this paragraph.
    private func after(_ source: Int) -> [Int] {
        var lost: [Int] = [], next = source + 1
        while !ends.contains(next), isLost(next) {
            lost.append(next)
            next += 1
        }
        return lost
    }

    /// Those that stood right in front of it, when nothing else is left there.
    private func before(_ source: Int) -> [Int] {
        var lost: [Int] = [], next = source - 1
        while !ends.contains(next + 1), isLost(next) {
            lost.insert(next, at: 0)
            next -= 1
        }
        let isOwned = !ends.contains(next + 1) && blocks.indices.contains(next) && blocks[next].element.name == "w:p"
        return isOwned ? [] : lost
    }

    /// What goes to this paragraph when nobody has changed it.
    func halves(around source: Int) -> (front: [XMLElement], back: [XMLElement]) {
        let before = before(source).flatMap(anchors(in:)), after = after(source).flatMap(anchors(in:))
        if before.isEmpty, after.isEmpty { return ([], []) }
        let own = anchors(in: source), last = blocks[source].units.count
        let front = Halves.left(of: before, meeting: "end", in: own.filter { $0.offset == 0 })
        let back = Halves.left(of: after, meeting: "begin", in: own.filter { $0.offset == last })
        return (front.map(\.element), back.map(\.element))
    }

    /// What goes to this paragraph when it has been changed.
    /// - Parameter new: what stands in it now.
    func anchors(for source: Int, in new: [WordUnit]) -> [WordSources.Anchor] {
        let after = after(source), before = before(source)
        if after.isEmpty, before.isEmpty { return [] }
        var end = new.count, isJoined = true, joined: [WordSources.Anchor] = [], deleted: [WordSources.Anchor] = []
        for number in after.reversed() {
            let anchors = anchors(in: number), units = blocks[number].units
            let same = isJoined ? zip(units.reversed(), new[..<end].reversed()).prefix { $0 == $1 }.count : 0
            isJoined = same > 0 && same == units.count
            end -= same
            let moved = anchors.map { anchor in
                WordSources.Anchor(
                    offset: max(end, end + same - (units.count - anchor.offset)), element: anchor.element
                )
            }
            if same > 0 { joined = moved + joined } else { deleted = moved + deleted }
        }
        let front = before.flatMap(anchors(in:)).map { WordSources.Anchor(offset: 0, element: $0.element) }
        let own = self.anchors(in: source), last = blocks[source].units.count
        return Halves.left(of: front, meeting: "end", in: own.filter { $0.offset == 0 })
            + Halves.left(of: deleted, meeting: "begin", in: own.filter { $0.offset == last }) + joined
    }

    private func anchors(in number: Int) -> [WordSources.Anchor] {
        blocks[number].leading.map { WordSources.Anchor(offset: 0, element: $0) } + blocks[number].anchors
    }
}
