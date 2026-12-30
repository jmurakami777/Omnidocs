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
    var pictures: Int { root.descendants("wp:docPr").compactMap { $0["id"].flatMap(Int.init) }.max() ?? 0 }
}

/// Finds the comments that begin and end inside of paragraphs that the editor can change.
enum CommentRanges {
    static func complete(in parent: XMLElement) -> Set<Int> {
        var starts: [Int: Int] = [:], ends: [Int: Int] = [:]
        visit(parent, &starts, &ends)
        return Set(starts.filter { $0.value == 1 && ends[$0.key] == 1 }.keys)
    }

    private static func visit(_ parent: XMLElement, _ starts: inout [Int: Int], _ ends: inout [Int: Int]) {
        for element in parent.elements {
            switch element.name {
            case "w:p": paragraph(element.elements, &starts, &ends)
            case "w:tbl", "w:tr", "w:tc", "w:sdtContent": visit(element, &starts, &ends)
            case "w:sdt": element.first("w:sdtContent").map { visit($0, &starts, &ends) }
            default: break
            }
        }
    }

    private static func paragraph(
        _ elements: [XMLElement], _ starts: inout [Int: Int], _ ends: inout [Int: Int]
    ) {
        guard elements.contains(where: { $0.name.hasPrefix("w:commentRange") || $0.name == "w:hyperlink" })
        else { return }
        // What is inside a field is kept as a whole.
        let elements = elements.flatMap(InlineReader.split)
        let fields = FieldScanner.fields(in: elements)
        var index = 0
        while index < elements.count {
            if let field = fields[index], field.address == nil {
                index = field.end + 1
                continue
            }
            let element = elements[index], id = element["w:id"].flatMap(Int.init)
            index += 1
            switch element.name {
            case "w:commentRangeStart": id.map { starts[$0, default: 0] += 1 }
            case "w:commentRangeEnd": id.map { ends[$0, default: 0] += 1 }
            case "w:hyperlink": paragraph(element.elements, &starts, &ends)
            default: break
            }
        }
    }
}
