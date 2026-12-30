import Foundation
import OOXMLCore

/// Adding, copying, deleting and sorting slides.
extension Deck {
    public struct Layout: Identifiable, Hashable, Sendable {
        public let id: PartName
        public let name: String
    }

    /// For the choice of a new slide.
    public var layouts: [Layout] {
        layoutParts.compactMap { part in
            contexts[part].map { Layout(id: part, name: $0.root.first("p:cSld")?["name"] ?? "") }
        }
    }

    public func layout(of slide: Int) -> PartName? { index(of: slide).flatMap { slides[$0].layout } }

    /// The layout that usually follows: after a title slide comes one with a title and a text.
    public func usualLayout(after slide: Int?) -> PartName? {
        let current = slide.flatMap(layout)
        if let current, contexts[current]?.root["type"] != "title" { return current }
        return layoutParts.first { contexts[$0]?.root["type"] == "obj" } ?? layoutParts.dropFirst().first
            ?? layoutParts.first
    }

    // MARK: New

    /// - Parameter place: 0 is in front of all others.
    /// - Returns: its number.
    @discardableResult
    public mutating func addSlide(_ layout: PartName, at place: Int) -> Int {
        let neighbor = slides.isEmpty ? nil : slides[min(max(place - 1, 0), slides.count - 1)]
        let part = package.freeName(main.folder + "slides/slide", "xml")
        var links = Relationships(of: part)
        _ = links.add("slideLayout", to: layout)
        let xml = SlideParts.slide(on: contexts[layout]?.shapes ?? [], beside: neighbor?.xml)
        return insert(xml, links, part, at: place)
    }

    private mutating func insert(_ xml: XMLElement, _ links: Relationships, _ part: PartName, at place: Int) -> Int {
        // From 256, as Office wants it. Layouts and masters use numbers above 2,147,483,648.
        let id = FileNumber.next(after: slides.map(\.id), from: 256)
        // The name is taken from now on.
        package.set(xml, for: part, type: OfficeType.slide)
        var slide = Slide(
            id: id, relationship: relationships.add("slide", to: part), part: part, xml: xml, relationships: links
        )
        slide.relationships = links
        slides.insert(slide, at: min(max(place, 0), slides.count))
        writeOrder()
        sort(id)
        return id
    }

    /// - Returns: the number of the copy, which comes right after the slide.
    @discardableResult
    public mutating func duplicateSlide(_ id: Int) throws(OfficeError) -> Int? {
        guard let index = index(of: id) else { return nil }
        let slide = slides[index], part = package.freeName(main.folder + "slides/slide", "xml")
        package.set(slide.xml, for: part, type: OfficeType.slide)
        let links = try copiedLinks(slide.relationships, of: part, from: slide.part, owner: nil, newOwner: nil)
        return insert(slide.xml, links, part, at: index + 1)
    }

    /// Pictures and layouts can belong to several slides. Charts, SmartArt and notes cannot.
    private static let shared: Set = [
        "slideLayout", "image", "hyperlink", "slide", "video", "audio", "media", "notesMaster", "theme",
    ]
    private mutating func copied(
        _ part: PartName, owner: PartName, newOwner: PartName
    ) throws(OfficeError) -> PartName {
        guard let data = try package.data(of: part) else { return part }
        var start = part.path.dropLast(part.fileExtension.count + 1)
        while start.last?.isNumber == true { start.removeLast() }
        let new = package.freeName(String(start), part.fileExtension)
        package.set(data, for: new, type: package.type(of: part))
        let links = try package.relationships(of: part)
        package.set(try copiedLinks(links, of: new, from: part, owner: owner, newOwner: newOwner), of: new)
        return new
    }

    /// - Parameter owner: the part that the original belongs to. Notes point back to their slide.
    private mutating func copiedLinks(
        _ links: Relationships, of copy: PartName, from original: PartName, owner: PartName?, newOwner: PartName?
    ) throws(OfficeError) -> Relationships {
        var places: [PartName: PartName] = [original: copy]
        if let owner { places[owner] = newOwner }
        for link in links.all {
            guard let part = link.part, !link.isExternal, places[part] == nil else { continue }
            let kind = String(link.kind)
            // Comments belong to the first slide only.
            if kind.lowercased().contains("comment") { continue }
            places[part] = Self.shared.contains(kind) ? part : try copied(part, owner: original, newOwner: copy)
        }
        let known = places
        return try links.copied(for: copy) { link throws(OfficeError) in link.part.flatMap { known[$0] } }
    }

    // MARK: Less

    /// The last slide stays.
    public mutating func deleteSlide(_ id: Int) {
        guard slides.count > 1, let index = index(of: id) else { return }
        let slide = slides.remove(at: index)
        relationships.remove(slide.relationship)
        writeOrder()
        presentation = SlideOrder.without(slide.id, slide.relationship, presentation)
        // Buttons on other slides that led there.
        for index in slides.indices {
            for link in slides[index].relationships.all("slide") where link.part == slide.part {
                slides[index].xml = SlideParts.withoutLink(link.id, slides[index].xml)
                slides[index].relationships.remove(link.id)
            }
        }
    }

    /// - Parameter place: the place that the slide has afterwards.
    public mutating func moveSlide(_ id: Int, to place: Int) {
        guard let index = index(of: id) else { return }
        let slide = slides.remove(at: index)
        slides.insert(slide, at: min(max(place, 0), slides.count))
        writeOrder()
        sort(id)
    }

    public mutating func setHidden(_ isHidden: Bool, slide id: Int) {
        guard let index = index(of: id), slides[index].isHidden != isHidden else { return }
        slides[index].xml["show"] = isHidden ? "0" : nil
    }

    private mutating func writeOrder() {
        let entries = slides.map { XMLElement("p:sldId", ["id": String($0.id), "r:id": $0.relationship]) }
        let known = Dictionary((presentation.first("p:sldIdLst")?.elements ?? []).map { ($0["id"] ?? "", $0) }) { $1 }
        let list = XMLElement("p:sldIdLst", [], entries.map { .element(known[$0["id"] ?? ""] ?? $0) })
        presentation = presentation.setting(list, order: SlideOrder.parts)
    }

    /// Slides can be sorted into sections. A slide belongs to the same one as the slide in front of it.
    private mutating func sort(_ id: Int) {
        let index = index(of: id) ?? 0, before = index > 0 ? slides[index - 1].id : nil
        presentation = SlideOrder.inSections(id, after: before, presentation)
    }
}

/// The lists of slides in a presentation.
enum SlideOrder {
    static let parts = [
        "p:sldMasterIdLst", "p:notesMasterIdLst", "p:handoutMasterIdLst", "p:sldIdLst", "p:sldSz", "p:notesSz",
        "p:smartTags", "p:embeddedFontLst", "p:custShowLst", "p:photoAlbum", "p:custDataLst", "p:kinsoku",
        "p:defaultTextStyle", "p:modifyVerifier", "p:extLst",
    ]

    static func inSections(_ id: Int, after before: Int?, _ presentation: XMLElement) -> XMLElement {
        let entry = XMLElement("p14:sldId", ["id": String(id)])
        var isPlaced = false
        let old = changed(presentation, "p14:sldIdLst") { list in
            var list = list
            list.children.removeAll { isEntry($0, id) }
            return list
        }
        return changed(old, "p14:sldIdLst") { list in
            guard !isPlaced else { return list }
            var list = list
            if let before {
                guard let place = list.children.firstIndex(where: { isEntry($0, before) }) else { return list }
                list.children.insert(.element(entry), at: place + 1)
            } else {
                list.children.insert(.element(entry), at: 0)
            }
            isPlaced = true
            return list
        }
    }

    static func without(_ id: Int, _ relationship: String, _ presentation: XMLElement) -> XMLElement {
        let new = changed(presentation, "p14:sldIdLst") { list in
            var list = list
            list.children.removeAll { isEntry($0, id) }
            return list
        }
        // Shows with only some of the slides.
        return changed(new, "p:sldLst") { list in
            var list = list
            list.children.removeAll { node in
                if case .element(let slide) = node { slide["r:id"] == relationship } else { false }
            }
            return list
        }
    }

    private static func isEntry(_ node: XMLNode, _ id: Int) -> Bool {
        if case .element(let entry) = node { entry["id"] == String(id) } else { false }
    }

    private static func changed(
        _ xml: XMLElement, _ name: String, _ change: (XMLElement) -> XMLElement
    ) -> XMLElement {
        if xml.name == name { return change(xml) }
        var copy = xml
        for index in copy.children.indices {
            guard case .element(let child) = copy.children[index] else { continue }
            copy.children[index] = .element(changed(child, name, change))
        }
        return copy
    }
}
