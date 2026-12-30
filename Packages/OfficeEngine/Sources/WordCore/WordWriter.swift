import OOXMLCore

/// Turns edited content back into the XML of the body, a header or a footer. What has not been changed is written
/// exactly as it was.
struct WordWriter {
    var inline: InlineWriter
    var numbering: WordNumbering
    private var plan: CommentPlan
    private var sections: SectionPlan
    private let removed: Set<Int>
    private let lost: LostParagraphs
    private var used: Set<Int> = []
    /// The content controls around rows and cells that have been written.
    var usedWrappers: Set<[Int]> = []
    let sources: WordSources
    /// The width of the text on a page in points. For new tables.
    let textWidth: Double

    /// - Parameters:
    ///   - comments: those that may begin and end somewhere else now.
    ///   - removed: comments that the user has deleted.
    ///   - setup: the pages of the last section.
    init(
        _ blocks: [WordBlock], shared: InlineWriter.Shared, numbering: WordNumbering, comments: Set<Int>,
        removed: Set<Int>, textWidth: Double, setup: XMLElement?
    ) {
        inline = InlineWriter(shared: shared)
        plan = CommentPlan(blocks, comments: comments, sources: shared.sources)
        sections = SectionPlan(blocks, sources: shared.sources, last: setup)
        lost = LostParagraphs(blocks, sources: shared.sources)
        sources = shared.sources
        self.numbering = numbering
        self.removed = removed
        self.textWidth = textWidth
    }

    /// - Parameter parent: the original `w:body`, `w:hdr` or `w:ftr`.
    mutating func write(_ blocks: [WordBlock], into parent: XMLElement) -> XMLElement {
        let isBody = parent.name == "w:body"
        let elements = isBody ? elements(for: blocks) : ending(elements(for: blocks))
        let setup = sections.last.map { [$0] } ?? []
        return XMLElement(
            parent.name, parent.attributes,
            (elements + sources.trailing.filter { !isRemoved($0) } + setup).map(XMLNode.element)
        )
    }

    /// Word refuses cells, headers and footers that do not end with a paragraph.
    func ending(_ elements: [XMLElement]) -> [XMLElement] {
        elements.last { !$0.name.hasSuffix("Start") && !$0.name.hasSuffix("End") }?.name == "w:p"
            ? elements : elements + [XMLElement("w:p")]
    }

    /// Goes past a block that is not written.
    mutating func skip() { _ = plan.step() }

    /// True for the first one with this number. Everything else is a copy.
    mutating func takes(_ source: Int?) -> Bool { source.map { used.insert($0).inserted } ?? false }

    // MARK: Blocks

    mutating func elements(for blocks: [WordBlock]) -> [XMLElement] {
        var elements: [XMLElement] = [], rest = blocks[...]
        while let block = rest.popFirst() {
            switch block {
            case .same(let source):
                elements += leading(source)
                let isFirst = takes(source), old = unchanged(source)
                let element = isFirst ? receiving(old, source) : Self.copy(of: old)
                elements.append(sections.applied(to: element, from: source))
            case .kept(let kept):
                _ = plan.step()
                guard let source = kept.source else { continue }
                elements += leading(source)
                let original = strip(sources.blocks[source].element)
                let element = takes(source) ? original : Self.copy(of: original)
                elements.append(sections.applied(to: element, from: source))
            case .paragraph(let paragraph):
                var parts = [paragraph]
                // One paragraph that has become several.
                while paragraph.source != nil, case .paragraph(let next)? = rest.first,
                      next.source == paragraph.source {
                    parts.append(next)
                    rest.removeFirst()
                }
                elements += paragraphs(parts)
            case .group(let source, let blocks):
                let inside = self.elements(for: blocks)
                if !inside.isEmpty { elements += leading(source) + [group(source, inside)] }
            case .table(let table):
                if let source = table.source { elements += leading(source) }
                elements.append(self.table(table))
            }
        }
        return elements
    }

    /// An unchanged paragraph, with the halves of bookmarks and fields from the deleted ones beside it.
    private func receiving(_ element: XMLElement, _ source: Int) -> XMLElement {
        guard element.name == "w:p" else { return element }
        let halves = lost.halves(around: source)
        let front = halves.front.filter { !isRemoved($0) }, back = halves.back.filter { !isRemoved($0) }
        let started = front.isEmpty ? element : element.inserting(front)
        return back.isEmpty ? started : started.appending(back)
    }

    private func leading(_ source: Int) -> [XMLElement] {
        used.contains(source) ? [] : sources.blocks[source].leading.filter { !isRemoved($0) }
    }

    /// Around other blocks, such as a content control.
    private mutating func group(_ source: Int, _ blocks: [XMLElement]) -> XMLElement {
        let original = sources.blocks[source].element
        let group = original.wrapping(blocks)
        return takes(source) ? group : Self.copy(of: group)
    }

    private mutating func paragraphs(_ parts: [WordParagraph]) -> [XMLElement] {
        guard let source = parts[0].source else { return parts.map { paragraph($0, original: nil, anchors: []) } }
        let block = sources.blocks[source], front = leading(source)
        guard takes(source) else {
            let original = Self.copy(of: block.element)
            return parts.map { paragraph($0, original: original, anchors: []) }
        }
        let anchors = block.anchors.filter { !isRemoved($0.element) }
        let places = AnchorMap.places(of: anchors, in: block.units, for: parts) { new in
            lost.anchors(for: source, in: new).filter { !isRemoved($0.element) }
        }
        return front + parts.enumerated().map { index, part in
            let original = index == 0 ? block.element : Self.copy(of: block.element)
            return paragraph(part, original: original, anchors: places[index])
        }
    }

    private mutating func paragraph(
        _ paragraph: WordParagraph, original: XMLElement?, anchors: [WordSources.Anchor]
    ) -> XMLElement {
        let step = plan.step(), setup = sections.take(paragraph.section)
        var properties = setting(
            lookOfEmpty: paragraph.layout.text,
            in: paragraph.layout.applied(to: original?.first("w:pPr")) { numbering.number(of: $0) }
        ).removing("w:sectPr")
        if let setup { properties = properties.setting(setup, order: WordLayout.order) }
        let content = inline.write(paragraph.inlines, anchors: anchors, starts: step.starts, ends: step.ends)
        return XMLElement(
            "w:p", original?.attributes ?? [],
            ((properties.children.isEmpty ? [] : [properties]) + content).map(XMLNode.element)
        )
    }

    private func setting(lookOfEmpty style: WordTextStyle?, in properties: XMLElement) -> XMLElement {
        guard let style else { return properties }
        let mark = properties.first("w:rPr"), old = mark?.withoutTrackedMarks
        let new = style.applied(to: style.look.map { sources.looks[$0] } ?? old, fonts: inline.shared.styles.fonts)
        if new == old ?? XMLElement("w:rPr") { return properties }
        let tracked = mark?.elements.filter { XMLElement.trackedMarks.contains($0.name) } ?? []
        let look = XMLElement("w:rPr", mark?.attributes ?? [], tracked.map(XMLNode.element) + new.children)
        return look.children.isEmpty
            ? properties.removing("w:rPr") : properties.setting(look, order: WordLayout.order)
    }

    // MARK: Unchanged elements

    /// Only comments can begin and end somewhere else now.
    mutating func unchanged(_ source: Int) -> XMLElement {
        let step = plan.step(), block = sources.blocks[source]
        // Whatever else has one of these numbers is a copy.
        used.formUnion(block.inside)
        inline.shared.used.formUnion(block.things)
        let oldStarts = Set(block.comments.starts), oldEnds = Set(block.comments.ends)
        var element = strip(block.element)
        if step.starts == oldStarts, step.ends == oldEnds { return element }
        element = element.removing(starts: oldStarts.subtracting(step.starts), ends: oldEnds.subtracting(step.ends))
        let starts = step.starts.subtracting(oldStarts).sorted().map {
            XMLElement("w:commentRangeStart", ["w:id": String($0)])
        }
        let ends = step.ends.subtracting(oldEnds).sorted().flatMap { id in
            [
                XMLElement("w:commentRangeEnd", ["w:id": String(id)]),
                WordComment.mark("w:commentReference", id: id, styles: inline.shared.styles),
            ]
        }
        if !starts.isEmpty { element = element.changingParagraph(isLast: false) { $0.inserting(starts) } ?? element }
        if !ends.isEmpty { element = element.changingParagraph(isLast: true) { $0.appending(ends) } ?? element }
        return element
    }

    func isRemoved(_ element: XMLElement) -> Bool {
        if removed.isEmpty { return false }
        let mark = element.name == "w:r" ? element.first("w:commentReference") : element
        guard let mark, mark.name.hasPrefix("w:comment"), let id = mark.whole("w:id") else { return false }
        return removed.contains(id)
    }

    private func strip(_ element: XMLElement) -> XMLElement {
        removed.isEmpty ? element : element.removing(starts: removed, ends: removed)
    }

    /// Without the numbers that may exist only once in a file.
    static func copy(of element: XMLElement) -> XMLElement {
        var copy = element
        for name in ["w14:paraId", "w14:textId", "wp14:anchorId", "wp14:editId"] { copy[name] = nil }
        copy.children = copy.children.compactMap { node in
            guard case .element(let child) = node else { return node }
            if ["w:bookmark", "w:commentRange", "w:perm"].contains(where: child.name.hasPrefix) { return nil }
            if copy.name == "w:sdtPr", child.name == "w:id" { return nil }
            // A remark or a footnote belongs to one place.
            let isMark = child.elements.contains {
                ["w:commentReference", "w:footnoteReference", "w:endnoteReference"].contains($0.name)
            }
            return isMark ? nil : .element(self.copy(of: child))
        }
        return copy
    }
}

extension XMLElement {
    /// Without the beginnings and ends of these comments, on all levels.
    fileprivate func removing(starts: Set<Int>, ends: Set<Int>) -> XMLElement {
        if starts.isEmpty, ends.isEmpty { return self }
        var copy = self
        copy.children = children.compactMap { node in
            guard case .element(let child) = node else { return node }
            let id = child.whole("w:id")
            switch child.name {
            case "w:commentRangeStart": return id.map(starts.contains) == true ? nil : node
            case "w:commentRangeEnd": return id.map(ends.contains) == true ? nil : node
            case "w:r":
                let id = child.first("w:commentReference")?.whole("w:id")
                return id.map(ends.contains) == true ? nil : node
            default: return .element(child.removing(starts: starts, ends: ends))
            }
        }
        return copy
    }

    /// Changes the first or the last paragraph in an element. Nil when there is none.
    fileprivate func changingParagraph(isLast: Bool, _ change: (XMLElement) -> XMLElement) -> XMLElement? {
        if name == "w:p" { return change(self) }
        var copy = self
        let places = isLast ? Array(children.indices.reversed()) : Array(children.indices)
        for index in places {
            guard case .element(let child) = children[index],
                  let new = child.changingParagraph(isLast: isLast, change) else { continue }
            copy.children[index] = .element(new)
            return copy
        }
        return nil
    }

    /// At the beginning of the text of a paragraph.
    fileprivate func inserting(_ elements: [XMLElement]) -> XMLElement {
        var copy = self
        let place = children.firstIndex { if case .element(let child) = $0 { child.name != "w:pPr" } else { false } }
        copy.children.insert(contentsOf: elements.map(XMLNode.element), at: place ?? children.count)
        return copy
    }

    fileprivate func appending(_ elements: [XMLElement]) -> XMLElement {
        XMLElement(name, attributes, children + elements.map(XMLNode.element))
    }
}
