import Foundation
import OOXMLCore

/// What the user has changed since the file was opened.
public struct WordEdits: Equatable, Sendable {
    /// A picture that was added.
    public struct Media: Equatable, Sendable {
        public let data: Data
        /// "png", "jpeg" or "gif".
        public let kind: String

        public init(_ data: Data, kind: String) {
            self.data = data
            self.kind = kind
        }
    }

    /// Nil: nothing.
    public var body: [WordBlock]?
    /// By the number of the header or footer.
    public var margins: [Int: [WordBlock]] = [:]
    /// All comments, also the old ones. Nil: nothing has changed. Those whose words are gone are not written.
    public var comments: [WordComment]?
    /// By the name that the editor uses.
    public var media: [String: Media] = [:]
    /// Who has made the changes. Empty: nobody says so.
    public var author = ""
    public var date = Date.now

    public init() {}

    public var isEmpty: Bool { body == nil && margins.isEmpty && comments == nil }
}

extension WordFile {
    /// Writes the file with all changes. `target` must not exist yet.
    public func write(_ edits: WordEdits, to target: URL) throws(OfficeError) {
        try changed(by: edits).write(to: target)
    }

    func changed(by edits: WordEdits) throws(OfficeError) -> OfficePackage {
        var package = package
        if edits.isEmpty { return package }
        let texts = [edits.body ?? []] + edits.margins.values
        let current = Set((edits.comments ?? comments).map(\.id)), known = Set(comments.map(\.id))
        var surroundings = WordStory.Surroundings(
            styles: styles, media: addMedia(edits.media, usedIn: texts, to: &package), isStrict: isStrict,
            textWidth: sections[0].textWidth,
            comments: body.rangedComments.intersection(current).union(current.subtracting(known)),
            removed: known.subtracting(current), numbering: numbering,
            pictures: ([body] + stories.values).map(\.pictures).max() ?? 0
        )
        // Comments can also disappear from a text that nobody has changed.
        var root = body.root, relationships = body.relationships
        if let blocks = edits.body ?? (surroundings.removed.isEmpty ? nil : body.unchanged) {
            (root, relationships) = try write(body, blocks, &surroundings, to: &package)
        }
        for (id, blocks) in edits.margins.sorted(by: { $0.key < $1.key }) {
            if let story = stories[id] {
                _ = try write(story, blocks, &surroundings, to: &package)
            } else if margins.indices.contains(id), blocks != [.paragraph(WordParagraph())] {
                try add(margins[id], blocks, &surroundings, to: &package, &root, &relationships)
            }
        }
        let remaining = remaining(of: edits.comments ?? comments, in: root)
        if remaining != comments { try write(remaining, to: &package, &relationships) }
        if surroundings.numbering.isChanged {
            write(surroundings.numbering.xml, "numbering", WordNumbering.type, to: &package, &relationships)
        }
        try addStyles(usedIn: texts, to: &package, &relationships)
        if root != body.root { package.set(inOwnWords(root), for: body.part) }
        if relationships != body.relationships { package.set(relationships, of: body.part) }
        try setDate(edits, in: &package)
        return package
    }

    private func inOwnWords(_ xml: XMLElement) -> XMLElement { isStrict ? xml.inStrictWords : xml }

    // MARK: Texts

    private func write(
        _ story: WordStory, _ blocks: [WordBlock], _ surroundings: inout WordStory.Surroundings,
        to package: inout OfficePackage
    ) throws(OfficeError) -> (XMLElement, Relationships) {
        guard let blocks = story.checked(blocks) else { throw .cannotWrite }
        let result = story.rewritten(blocks, surroundings)
        surroundings.numbering = result.numbering
        surroundings.pictures = result.pictures
        if story.part != body.part {
            if result.root != story.root { package.set(inOwnWords(result.root), for: story.part) }
            if result.relationships != story.relationships {
                package.set(result.relationships, of: story.part)
            }
        }
        return (result.root, result.relationships)
    }

    /// A header or footer that the file did not have.
    private func add(
        _ margin: WordMargin, _ blocks: [WordBlock], _ surroundings: inout WordStory.Surroundings,
        to package: inout OfficePackage, _ document: inout XMLElement, _ relationships: inout Relationships
    ) throws(OfficeError) {
        let place = margin.kind.place.rawValue
        let part = package.freeName("/word/" + place, "xml")
        let name = margin.kind.place == .header ? "w:hdr" : "w:ftr"
        let story = WordStory(
            part: part, root: WordTemplates.root(name, isStrict: isStrict), relationships: Relationships(of: part),
            styles: styles
        )
        // Nothing in it can refer to anything in the file.
        let result = story.rewritten(blocks.map(\.withoutSources), surroundings)
        surroundings.numbering = result.numbering
        surroundings.pictures = result.pictures
        let type = "application/vnd.openxmlformats-officedocument.wordprocessingml.\(place)+xml"
        package.set(inOwnWords(result.root), for: part, type: type)
        if !result.relationships.all.isEmpty { package.set(result.relationships, of: part) }
        let reference = XMLElement("w:\(place)Reference", [
            "w:type": margin.kind.pages.rawValue, "r:id": relationships.add(place, to: part),
        ])
        guard let body = document.first("w:body") else { return }
        // The first section has it, and all others that do not say anything else.
        var isDone = false
        var new = body.changingSetups { setup in
            defer { isDone = true }
            return isDone ? setup : XMLElement(setup.name, setup.attributes, [.element(reference)] + setup.children)
        }
        if !isDone { new.children.append(.element(XMLElement("w:sectPr", [:], [reference]))) }
        document = document.setting(new)
    }

    // MARK: Other parts

    private func write(
        _ xml: XMLElement, _ kind: String, _ type: String, to package: inout OfficePackage,
        _ relationships: inout Relationships
    ) {
        if let part = relationships.first(kind)?.part {
            package.set(inOwnWords(xml), for: part, type: package.contains(part) ? nil : type)
            return
        }
        let part = PartName("/word/\(kind).xml")
        package.set(inOwnWords(xml), for: part, type: type)
        _ = relationships.add(kind, to: part)
    }

    private func write(
        _ comments: [WordComment], to package: inout OfficePackage, _ relationships: inout Relationships
    ) throws(OfficeError) {
        let part = relationships.first("comments")?.part
        let old = try part.flatMap { part throws(OfficeError) in try package.xml(of: part) }
        if old == nil, comments.isEmpty { return }
        let new = WordComment.changing(old, to: comments, styles: styles, isStrict: isStrict)
        if new != old { write(new, "comments", WordComment.type, to: &package, &relationships) }
    }

    /// Who deletes some words also deletes what others have said about them. Comments of other texts, such as
    /// footnotes, were never in the body.
    private func remaining(of comments: [WordComment], in root: XMLElement) -> [WordComment] {
        let known = Set(self.comments.map(\.id)), before = Self.comments(in: body.root), now = Self.comments(in: root)
        return comments.filter { now.contains($0.id) || (known.contains($0.id) && !before.contains($0.id)) }
    }

    private static func comments(in root: XMLElement) -> Set<Int> {
        Set(root.descendants("w:commentReference").compactMap { $0["w:id"].flatMap(Int.init) })
    }

    /// The styles that the file did not have until now.
    private func addStyles(
        usedIn texts: [[WordBlock]], to package: inout OfficePackage, _ relationships: inout Relationships
    ) throws(OfficeError) {
        let used = Set(texts.joined().flatMap(\.styles))
        let new = styles.all.filter { $0.isNew && used.contains($0.id) }.map(\.element)
        if new.isEmpty { return }
        let part = relationships.first("styles")?.part
        var xml = try part.flatMap { part throws(OfficeError) in try package.xml(of: part) }
            ?? WordTemplates.root("w:styles", isStrict: isStrict)
        xml.children += new.map(XMLNode.element)
        let type = "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"
        write(xml, "styles", type, to: &package, &relationships)
    }

    private func addMedia(
        _ media: [String: WordEdits.Media], usedIn texts: [[WordBlock]], to package: inout OfficePackage
    ) -> [String: PartName] {
        let used = Set(texts.joined().flatMap(\.newMedia))
        var parts: [String: PartName] = [:]
        for (name, picture) in media.sorted(by: { $0.key < $1.key }) where used.contains(name) {
            let part = package.freeName("/word/media/image", picture.kind)
            package.set(picture.data, for: part, type: "image/" + picture.kind)
            parts[name] = part
        }
        return parts
    }

    /// Who has changed the file, and when.
    private func setDate(_ edits: WordEdits, in package: inout OfficePackage) throws(OfficeError) {
        guard let part = try package.relationships(of: nil).first("core-properties")?.part,
              var xml = try package.xml(of: part) else { return }
        let date = edits.date.formatted(Date.ISO8601FormatStyle(timeZone: .gmt))
        xml = xml.setting(XMLElement(
            "dcterms:modified", [XMLAttribute("xsi:type", "dcterms:W3CDTF")], [.text(date)]
        ))
        xml = xml.setting(XMLElement("cp:lastModifiedBy", [], edits.author.isEmpty ? [] : [.text(edits.author)]))
        for (prefix, name) in [
            ("dcterms", "http://purl.org/dc/terms/"), ("xsi", "http://www.w3.org/2001/XMLSchema-instance"),
        ] where xml["xmlns:" + prefix] == nil {
            xml["xmlns:" + prefix] = name
        }
        package.set(xml, for: part)
    }
}

// MARK: Looking through blocks

extension WordBlock {
    /// Every paragraph, on all levels.
    var paragraphs: [WordParagraph] {
        switch self {
        case .paragraph(let paragraph): [paragraph]
        case .group(_, let blocks): blocks.flatMap(\.paragraphs)
        case .table(let table):
            table.rows.flatMap { ($0.cells ?? []).flatMap { ($0.blocks ?? []).flatMap(\.paragraphs) } }
        case .kept, .same: []
        }
    }

    fileprivate var styles: [String] { paragraphs.compactMap(\.layout.style) }

    fileprivate var newMedia: [String] {
        paragraphs.flatMap(\.inlines).compactMap {
            if case .picture(let picture, _) = $0, picture.source == nil { picture.media } else { nil }
        }
    }
}
