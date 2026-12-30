import Foundation
import OOXMLCore

/// What the editor page gets to show a file.
struct PageDocument: Codable, Equatable, Sendable {
    struct Style: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var css: String?
        /// The style of the paragraph that follows when somebody presses Return at the end.
        var next: String?
        /// 1 to 9 for headings.
        var heading: Int?
        /// Whether people choose it from the list.
        var isListed: Bool
        /// The values that a paragraph has without saying so. For the buttons of the editor.
        var layout: PageNode.Attributes
        var text: [PageNode.Mark]
    }

    /// The look of some text that says more than the editor can change.
    struct Look: Codable, Equatable, Sendable {
        var css: String?
        /// The values among them that the buttons of the editor show.
        var text: [PageNode.Mark]
    }

    struct Paper: Codable, Equatable, Sendable {
        var width: Double
        var height: Double
        var top: Double
        var bottom: Double
        var left: Double
        var right: Double
    }

    var blocks: [PageNode]
    var looks: [Look]
    var styles: [Style]
    /// The style of paragraphs that name none.
    var standard: String?
    var lists: [String: PageList]
    var papers: [Paper]
    /// Names of fonts, each with others that look similar. Not every font of Office exists on an iPhone.
    var fonts: [String: String]
    /// Word's names for the colors of its marker.
    var highlights: [String: String]
}

/// What the editor page sends back.
struct PageText: Codable, Equatable, Sendable {
    var blocks: [PageNode]
}

extension WordFile {
    /// The body, or a header or footer, in the language of the editor page.
    /// - Parameter margin: the number of a header or footer. Nil: the body.
    public func page(margin: Int? = nil) throws(OfficeError) -> Data {
        let story = margin.map { stories[$0] } ?? body
        let nodes = story.map { story in story.blocks.map { PageNode($0, story.sources) } } ?? []
        let section = margin.flatMap { number in margins.first { $0.id == number }?.section }
        let papers = section.map { [sections[$0]] } ?? sections
        let document = PageDocument(
            // An editor needs something to write in.
            blocks: nodes.isEmpty ? [PageNode(type: "paragraph")] : nodes,
            looks: story?.sources.looks.map {
                PageDocument.Look(css: styles.css(ofText: $0).text, text: Self.marks(styles.look(of: $0)))
            } ?? [],
            styles: styles.all.filter { $0.kind == "paragraph" }.map(style), standard: styles.standard("paragraph")?.id,
            lists: numbering.lists(styles: styles).merging(WordNumbering.templates) { old, _ in old },
            papers: papers.map {
                PageDocument.Paper(
                    width: $0.width, height: $0.height, top: $0.top, bottom: $0.bottom, left: $0.left, right: $0.right
                )
            },
            fonts: Dictionary(uniqueKeysWithValues: Set(nodes.flatMap(\.fonts) + Self.usualFonts).map {
                ($0, PageCSS.family($0))
            }),
            highlights: PageCSS.highlights.mapValues { "#" + $0 }
        )
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try encoder.encode(document)
        } catch {
            throw .damaged
        }
    }

    /// What the editor offers beside the fonts that a file already uses.
    public static let usualFonts = [
        "Arial", "Calibri", "Cambria", "Courier New", "Georgia", "Times New Roman", "Verdana",
    ]

    private func style(_ style: WordStyles.Style) -> PageDocument.Style {
        let layout = styles.layout(ofParagraph: style.id)
        let paragraph = PageNode(.paragraph(WordParagraph(layout: layout)), WordSources())
        let level = style.element.at("w:pPr", "w:outlineLvl")?["w:val"].flatMap(Int.init)
        let heading = WordStyles.heading(style.name) ?? level.flatMap { $0 < 9 ? $0 + 1 : nil }
        let isBasic = style.isDefault || style.isNew || heading != nil
        return PageDocument.Style(
            id: style.id, name: style.title, css: styles.css(ofParagraph: style.id).text,
            next: styles[style.element.first("w:next")?["w:val"]]?.id, heading: heading,
            isListed: isBasic || (!style.isHidden && style.element.first("w:qFormat") != nil),
            layout: paragraph.attrs ?? PageNode.Attributes(), text: Self.marks(styles.look(ofText: style.id))
        )
    }

    private static func marks(_ style: WordTextStyle) -> [PageNode.Mark] { PageNode(.text("", style)).marks ?? [] }

    /// Reads what the editor page has sent.
    public static func blocks(fromPage data: Data) throws(OfficeError) -> [WordBlock] {
        let nodes: [PageNode]
        do {
            nodes = try JSONDecoder().decode(PageText.self, from: data).blocks
        } catch {
            throw .cannotWrite
        }
        var blocks: [WordBlock] = []
        for node in nodes {
            // Leaving something out without a word would be the worst that can happen.
            guard let block = WordBlock(node) else { throw .cannotWrite }
            blocks.append(block)
        }
        return blocks
    }
}

extension WordStyles {
    /// "heading 2" is 2. Word uses these names in all languages.
    static func heading(_ name: String) -> Int? {
        let words = name.lowercased().split(separator: " ")
        guard words.count == 2, words[0] == "heading", let level = Int(words[1]), (1...9).contains(level)
        else { return nil }
        return level
    }
}

extension WordStyles.Style {
    /// As Word shows it: with a capital letter.
    var title: String { name.prefix(1).uppercased() + name.dropFirst() }
}
