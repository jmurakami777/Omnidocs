import OOXMLCore

/// Takes out what nothing in the file points to any more. Otherwise a deleted slide could still be read.
enum PackageSweeper {
    static func sweep(_ package: inout OfficePackage) throws(OfficeError) {
        var reached: Set<PartName> = [], open: [PartName] = []
        for link in try package.relationships(of: nil).all { if let part = link.part { open.append(part) } }
        while let part = open.popLast() {
            guard reached.insert(part).inserted else { continue }
            for link in try package.relationships(of: part).all { if let part = link.part { open.append(part) } }
        }
        for part in package.names where isSwept(part) && !reached.contains(part) {
            package.remove(part)
            package.set(Relationships(of: part), of: part)
        }
    }

    /// Only parts of a presentation, and never the lists of links themselves.
    private static func isSwept(_ part: PartName) -> Bool {
        part.path.hasPrefix("/ppt/") && part.fileExtension != "rels"
    }
}

extension Deck.Slide {
    /// Links to pictures and the like that the slide still mentions.
    var linksInUse: Relationships {
        var words: Set<String> = []
        Self.collect(xml, &words)
        var links = relationships
        for link in relationships.all where Self.mentioned.contains(String(link.kind)) && !words.contains(link.id) {
            links.remove(link.id)
        }
        // Drawings of SmartArt are mentioned only by its data.
        if links.first("diagramData") == nil { links.all("diagramDrawing").forEach { links.remove($0.id) } }
        return links
    }

    private static let mentioned: Set = [
        "image", "hyperlink", "chart", "chartEx", "slide", "video", "audio", "media", "oleObject", "package",
        "diagramData", "diagramLayout", "diagramQuickStyle", "diagramColors",
    ]

    private static func collect(_ xml: XMLElement, _ words: inout Set<String>) {
        for attribute in xml.attributes where attribute.name.contains(":") { words.insert(attribute.value) }
        for child in xml.elements { collect(child, &words) }
    }
}
