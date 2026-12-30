import OOXMLCore

/// Decides where sections end, and with which page setup. When the end of a section has been deleted, its text belongs
/// to the next one. That one may have taken its headers and footers from the section that is gone now.
struct SectionPlan {
    /// Of all sections that end inside the text.
    private var setups: [Int: XMLElement] = [:]
    /// Of the last section. It belongs to the body.
    private(set) var last: XMLElement?
    private let sources: WordSources

    init(_ blocks: [WordBlock], sources: WordSources, last: XMLElement?) {
        self.sources = sources
        let left = Set(blocks.flatMap { $0.sections(sources) })
        var gone: [XMLElement] = []
        for (number, setup) in sources.setups.enumerated() {
            let setup = setup.element.takingOver(gone)
            if left.contains(number) { setups[number] = setup }
            gone = left.contains(number) ? [] : setup.margins
        }
        self.last = gone.isEmpty ? last : (last ?? XMLElement("w:sectPr")).takingOver(gone)
    }

    /// Each section ends only once. Whatever else says so is a copy.
    mutating func take(_ number: Int?) -> XMLElement? { number.flatMap { setups.removeValue(forKey: $0) } }

    /// A block that has not been changed, or a copy of one.
    mutating func applied(to element: XMLElement, from source: Int) -> XMLElement {
        var numbers = sources.sections(in: source)[...]
        return numbers.isEmpty ? element : element.changingSetups { _ in take(numbers.popFirst()) }
    }
}

extension WordSources {
    /// The numbers of the sections that end in a block.
    fileprivate func sections(in source: Int) -> [Int] {
        let inside = blocks[source].inside
        return setups.indices.filter { setups[$0].block == source || inside.contains(setups[$0].block) }
    }
}

extension WordBlock {
    fileprivate func sections(_ sources: WordSources) -> [Int] {
        switch self {
        case .paragraph(let paragraph): paragraph.section.map { [$0] } ?? []
        case .group(_, let blocks): blocks.flatMap { $0.sections(sources) }
        case .same(let source): sources.sections(in: source)
        case .kept(let kept): kept.source.map(sources.sections) ?? []
        case .table: []
        }
    }
}

extension XMLElement {
    /// The page setups between the blocks in here, from top to bottom.
    var setups: [XMLElement] {
        switch name {
        case "w:p": at("w:pPr", "w:sectPr").map { [$0] } ?? []
        case "w:sdt": first("w:sdtContent")?.elements.flatMap(\.setups) ?? []
        default: []
        }
    }

    /// Changes all page setups between the blocks in here, from top to bottom. Nil removes one.
    func changingSetups(_ change: (XMLElement) -> XMLElement?) -> XMLElement {
        var copy = self
        copy.children = children.compactMap { node -> XMLNode? in
            guard case .element(let child) = node else { return node }
            switch child.name {
            case "w:sectPr": return change(child).map(XMLNode.element)
            case "w:p", "w:pPr", "w:sdt", "w:sdtContent": return .element(child.changingSetups(change))
            default: return node
            }
        }
        return copy
    }

    fileprivate var margins: [XMLElement] {
        elements.filter { ["w:headerReference", "w:footerReference"].contains($0.name) }
    }

    /// A page setup only names the headers and footers that differ from the section in front of it.
    fileprivate func takingOver(_ others: [XMLElement]) -> XMLElement {
        let own = margins
        let new = others.filter { other in
            !own.contains { $0.name == other.name && ($0["w:type"] ?? "default") == (other["w:type"] ?? "default") }
        }
        return XMLElement(name, attributes, new.map(XMLNode.element) + children)
    }
}
