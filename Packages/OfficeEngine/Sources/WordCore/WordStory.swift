import OOXMLCore

/// One text of a file: the body, a header or a footer. Each has its own pictures and links.
struct WordStory: Sendable {
    let part: PartName
    let root: XMLElement
    let relationships: Relationships
    let blocks: [WordBlock]
    let sources: WordSources
    /// Comments that may be written anew when the text has changed.
    let rangedComments: Set<Int>

    init(
        part: PartName, root: XMLElement, relationships: Relationships, styles: WordStyles, comments: Set<Int> = []
    ) {
        self.part = part
        self.root = root
        self.relationships = relationships
        let parent = Self.parent(in: root)
        rangedComments = CommentRanges.complete(in: parent).intersection(comments)
        var reader = WordReader(
            context: WordContext(
                fonts: styles.fonts, relationships: relationships, comments: comments, rangedComments: rangedComments
            ),
            styles: styles
        )
        blocks = reader.read(parent)
        sources = reader.sources
    }

    /// The element with the paragraphs.
    private static func parent(in root: XMLElement) -> XMLElement {
        root.name == "w:document" ? root.first("w:body") ?? XMLElement("w:body") : root
    }

    /// What is written, and what has been added to the rest of the file on the way.
    struct Result {
        let root: XMLElement
        let relationships: Relationships
        let numbering: WordNumbering
        let pictures: Int
    }

    struct Surroundings {
        let styles: WordStyles
        let media: [String: PartName]
        let isStrict: Bool
        let textWidth: Double
        let comments: Set<Int>
        let removed: Set<Int>
        var numbering: WordNumbering
        var pictures: Int
    }

    func rewritten(_ blocks: [WordBlock], _ surroundings: Surroundings) -> Result {
        let old = Self.parent(in: root)
        let shared = InlineWriter.Shared(
            sources: sources, styles: surroundings.styles, media: surroundings.media, relationships: relationships,
            pictures: surroundings.pictures, isStrict: surroundings.isStrict
        )
        var writer = WordWriter(
            blocks, shared: shared, numbering: surroundings.numbering, comments: surroundings.comments,
            removed: surroundings.removed, textWidth: surroundings.textWidth, setup: old.first("w:sectPr")
        )
        let new = PairCleaner.cleaned(writer.write(blocks, into: old), original: old)
        var root = root.name == "w:document" ? root.setting(new) : new
        if root["xmlns:r"] == nil {
            root["xmlns:r"] = WordTemplates.references(isStrict: surroundings.isStrict)
        }
        return Result(
            root: root, relationships: writer.inline.shared.relationships, numbering: writer.numbering,
            pictures: writer.inline.shared.pictures
        )
    }

    /// The highest number that a picture has.
    var pictures: Int { FileNumber.next(after: root.descendants("wp:docPr").compactMap { $0.whole("id") }) - 1 }
}

/// Finds the comments that begin and end inside of paragraphs that the editor can change, with words between.
struct CommentRanges {
    private var starts: [Int: Int] = [:]
    private var ends: [Int: Int] = [:]
    private var open: Set<Int> = []
    /// Those with something in them. A comment about a place only has no words that the page could mark.
    private var filled: Set<Int> = []

    static func complete(in parent: XMLElement) -> Set<Int> {
        var ranges = CommentRanges()
        ranges.visit(parent)
        return Set(ranges.starts.filter { $0.value == 1 && ranges.ends[$0.key] == 1 }.keys)
            .intersection(ranges.filled)
    }

    private mutating func visit(_ parent: XMLElement) {
        for element in parent.elements {
            switch element.name {
            case "w:p": paragraph(element.elements)
            case "w:tbl", "w:tr", "w:tc", "w:sdtContent", "w:customXml": visit(element)
            case "w:sdt": element.first("w:sdtContent").map { visit($0) }
            default: break
            }
        }
    }

    private mutating func paragraph(_ elements: [XMLElement]) {
        guard !open.isEmpty || elements.contains(where: {
            $0.name.hasPrefix("w:commentRange") || $0.name == "w:hyperlink"
        }) else { return }
        // What is inside a field is kept as a whole.
        let elements = elements.flatMap(InlineReader.split)
        let fields = FieldScanner.fields(in: elements)
        var index = 0
        while index < elements.count {
            if let field = fields[index], field.address == nil {
                index = field.end + 1
                filled.formUnion(open)
                continue
            }
            let element = elements[index], id = element.whole("w:id")
            index += 1
            switch element.name {
            case "w:commentRangeStart":
                guard let id else { break }
                starts[id, default: 0] += 1
                open.insert(id)
            case "w:commentRangeEnd":
                guard let id else { break }
                ends[id, default: 0] += 1
                open.remove(id)
            case "w:hyperlink": paragraph(element.elements)
            default: if Self.isShown(element) { filled.formUnion(open) }
            }
        }
    }

    /// Whether the page gets something for it.
    private static func isShown(_ element: XMLElement) -> Bool {
        if element.name != "w:r" {
            return !["w:pPr", "w:proofErr"].contains(element.name) && !element.name.hasSuffix("Start")
                && !element.name.hasSuffix("End")
        }
        guard let child = element.elements.last else { return false }
        if child.name == "w:t" { return !child.text.isEmpty }
        return ![
            "w:rPr", "w:lastRenderedPageBreak", "w:commentReference", "w:fldChar", "w:instrText", "w:delText",
            "w:delInstrText",
        ].contains(child.name)
    }
}
