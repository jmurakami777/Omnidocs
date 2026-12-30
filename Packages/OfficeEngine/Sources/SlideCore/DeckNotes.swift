import OOXMLCore

/// What the speaker wants to say. It is a small page of its own for each slide.
extension Deck {
    public func notes(of slide: Int) -> String {
        guard let index = index(of: slide), let part = slides[index].relationships.first("notesSlide")?.part,
            let page = try? package.xml(of: part), let body = Self.notesBody(page) else { return "" }
        return SlideTextEdit(body).paragraphs.map { $0.runs.map(\.text).joined() }.joined(separator: "\n")
    }

    private static func notesBody(_ page: XMLElement) -> XMLElement? {
        notesShape(page)?.first("p:txBody")
    }

    private static func notesShape(_ page: XMLElement) -> XMLElement? {
        page.at("p:cSld", "p:spTree")?.elements.first { SlideContext.placeholder($0)?.kind == .body }
    }

    public mutating func setNotes(_ text: String, of slide: Int) throws(OfficeError) {
        guard text != notes(of: slide), let index = index(of: slide) else { return }
        let part: PartName
        if let known = slides[index].relationships.first("notesSlide")?.part {
            part = known
        } else {
            part = try addNotes(to: index)
        }
        guard let page = try package.xml(of: part), let shape = Self.notesShape(page),
            let id = ShapeTree.id(shape) else { return }
        // Bold words and the like stay where the lines have not changed.
        let old = shape.first("p:txBody") ?? SlideParts.body([])
        let known = SlideTextEdit(old).paragraphs
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let paragraphs = lines.enumerated().map { number, line -> SlideTextEdit.Paragraph in
            let before = known.indices.contains(number) ? known[number] : nil
            if let before, before.runs.map(\.text).joined() == line { return before }
            let run = SlideTextEdit.Run(text: line, properties: before?.runs.first?.properties)
            return .init(runs: line.isEmpty ? [] : [run], properties: before?.properties, end: before?.end)
        }
        let body = SlideTextEdit(paragraphs: paragraphs).written(to: old)
        package.set(page.changing("p:cSld") { data in
            data.changing("p:spTree") { ShapeTree.changing($0, id) { [$0.setting(body)] } }
        }, for: part)
    }

    private mutating func addNotes(to index: Int) throws(OfficeError) -> PartName {
        let master = try notesMaster()
        let part = package.freeName(main.folder + "notesSlides/notesSlide", "xml")
        var links = Relationships(of: part)
        _ = links.add("notesMaster", to: master)
        _ = links.add("slide", to: slides[index].part)
        package.set(DeckTemplate.notesPage, for: part, type: OfficeType.notes)
        package.set(links, of: part)
        _ = slides[index].relationships.add("notesSlide", to: part)
        return part
    }

    private mutating func notesMaster() throws(OfficeError) -> PartName {
        if let known = relationships.first("notesMaster")?.part { return known }
        let part = package.freeName(main.folder + "notesMasters/notesMaster", "xml")
        let theme = package.freeName(main.folder + "theme/theme", "xml")
        let first = contexts.values.first { $0.below == nil }?.relationships.first("theme")?.part
        let own = try first.flatMap { part throws(OfficeError) in try package.xml(of: part) }
        package.set(own ?? DeckTemplate.theme(.office), for: theme, type: OfficeType.theme)
        var links = Relationships(of: part)
        _ = links.add("theme", to: theme)
        package.set(DeckTemplate.notesMaster, for: part, type: OfficeType.notesMaster)
        package.set(links, of: part)
        let link = relationships.add("notesMaster", to: part)
        let entry = XMLElement("p:notesMasterId", ["r:id": link])
        presentation = presentation.setting(
            XMLElement("p:notesMasterIdLst", [:], [entry]), order: SlideOrder.parts
        )
        return part
    }
}
