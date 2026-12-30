/// One node in the language of the editor page (ProseMirror). All kinds share one type, because an attribute that is
/// missing gets its usual value there.
struct PageNode: Codable, Equatable, Sendable {
    var type: String?
    /// The number of a block that the user has not changed. Then everything else is missing.
    var same: Int?
    var attrs: Attributes?
    var content: [PageNode]?
    var marks: [Mark]?
    var text: String?

    struct Attributes: Codable, Equatable, Sendable {
        var source: Int?
        // Paragraphs
        var style: String?
        var align: WordLayout.Alignment?
        var line: Double?
        var before: Double?
        var after: Double?
        var indent: Double?
        var first: Double?
        var list: String?
        var level: Int?
        var page: Bool?
        /// The look of text that somebody writes into it when it is empty.
        var text: [Mark]?
        /// The number of the section that ends here. Only for the screen.
        var section: Int?
        // Cells
        var colspan: Int?
        var rowspan: Int?
        var colwidth: [Double]?
        // Pictures and what is only shown
        var media: String?
        var width: Double?
        var height: Double?
        var label: String?
        var kind: String?
        /// Only for the screen.
        var css: String?
    }

    struct Mark: Codable, Equatable, Sendable {
        var type: String
        var attrs: MarkAttributes?
    }

    struct MarkAttributes: Codable, Equatable, Sendable {
        var on: Bool?
        var value: String?
        var size: Double?
        var source: Int?
        var id: Int?
    }
}

extension PageNode {
    /// The names of all fonts that something in here asks for.
    var fonts: [String] {
        let own = (marks ?? []) + (attrs?.text ?? [])
        return own.compactMap { $0.type == "font" ? $0.attrs?.value : nil } + (content ?? []).flatMap(\.fonts)
    }
}

// MARK: To the page

extension PageNode {
    init(_ block: WordBlock, _ sources: WordSources) {
        switch block {
        case .paragraph(let paragraph):
            self.init(type: "paragraph", attrs: Attributes(paragraph), content: paragraph.inlines.map(PageNode.init))
            attrs?.css = paragraph.source.flatMap { sources.blocks[$0].css }
            attrs?.section = paragraph.source.flatMap { sources.sections[$0] }
        case .table(let table):
            self.init(
                type: "table",
                attrs: Attributes(source: table.source, css: table.source.flatMap { sources.blocks[$0].css }),
                content: table.rows.map { PageNode($0, sources) }
            )
        case .group(let source, let blocks):
            self.init(
                type: "group", attrs: Attributes(source: source), content: blocks.map { PageNode($0, sources) }
            )
        case .kept(let kept): self.init(type: "kept_block", attrs: Attributes(kept))
        case .same(let source): self.init(same: source)
        }
    }

    private init(_ row: WordRow, _ sources: WordSources) {
        self.init(
            type: "table_row", attrs: Attributes(source: row.source),
            content: (row.cells ?? []).map { cell in
                PageNode(
                    type: "table_cell",
                    attrs: Attributes(
                        source: cell.source, colspan: cell.columns, rowspan: cell.rows,
                        colwidth: cell.widths.isEmpty ? nil : cell.widths, kind: cell.isGap ? "gap" : nil,
                        css: cell.source.flatMap { sources.blocks[$0].css }
                    ),
                    content: (cell.blocks ?? []).map { PageNode($0, sources) }
                )
            }
        )
    }

    init(_ inline: WordInline) {
        let marks = Self.marks(of: inline.style)
        switch inline {
        case .text(let text, _): self.init(type: "text", marks: marks, text: text)
        case .pause(let kind, _): self.init(type: "pause", attrs: Attributes(kind: kind.rawValue), marks: marks)
        case .picture(let picture, _):
            let attributes = Attributes(
                source: picture.source, media: picture.media, width: picture.width, height: picture.height,
                label: picture.description
            )
            self.init(type: "picture", attrs: attributes, marks: marks)
        case .kept(let kept, _): self.init(type: "kept", attrs: Attributes(kept), marks: marks)
        }
    }

    fileprivate static func marks(of style: WordTextStyle) -> [Mark]? {
        var marks: [Mark] = []
        func add(_ type: String, _ attributes: MarkAttributes?) {
            if let attributes { marks.append(Mark(type: type, attrs: attributes)) }
        }
        add("look", style.look.map { MarkAttributes(id: $0) })
        add("link", style.link.map { MarkAttributes(value: $0.address, source: $0.source) })
        style.comments.forEach { add("comment", MarkAttributes(id: $0)) }
        add("font", style.font.map { MarkAttributes(value: $0) })
        add("size", style.size.map { MarkAttributes(size: $0) })
        add("color", style.color.map { MarkAttributes(value: $0) })
        add("highlight", style.highlight.map { MarkAttributes(value: $0) })
        add("position", style.position.map { MarkAttributes(value: $0) })
        add("strike", style.isStruck.map { MarkAttributes(on: $0) })
        add("underline", style.underline.map { MarkAttributes(value: $0) })
        add("italic", style.isItalic.map { MarkAttributes(on: $0) })
        add("bold", style.isBold.map { MarkAttributes(on: $0) })
        return marks.isEmpty ? nil : marks
    }
}

extension PageNode.Attributes {
    fileprivate init(_ paragraph: WordParagraph) {
        let layout = paragraph.layout
        self.init(
            source: paragraph.source, style: layout.style, align: layout.alignment, line: layout.lineHeight,
            before: layout.before, after: layout.after, indent: layout.indent, first: layout.firstLine,
            list: layout.list, level: layout.level, page: layout.startsPage,
            text: layout.text.map { PageNode.marks(of: $0) ?? [] }
        )
    }

    fileprivate init(_ kept: WordKept) {
        self.init(source: kept.source, label: kept.label, kind: kept.kind.rawValue)
    }
}

// MARK: From the page

extension WordBlock {
    /// Nil for something that the page should never send.
    init?(_ node: PageNode) {
        if let same = node.same {
            self = .same(same)
            return
        }
        let attributes = node.attrs ?? PageNode.Attributes()
        switch node.type {
        case "paragraph":
            self = .paragraph(WordParagraph(
                source: attributes.source, layout: WordLayout(attributes),
                inlines: WordInline.joined((node.content ?? []).compactMap(WordInline.init))
            ))
        case "table":
            self = .table(WordTable(source: attributes.source, rows: (node.content ?? []).map(WordRow.init)))
        case "group":
            let blocks = (node.content ?? []).compactMap(WordBlock.init)
            guard let source = attributes.source else { return nil }
            self = .group(source: source, blocks: blocks)
        case "kept_block":
            self = .kept(WordKept(attributes))
        default: return nil
        }
    }
}

extension WordRow {
    fileprivate init(_ node: PageNode) {
        if let same = node.same {
            self.init(source: same, cells: nil)
        } else {
            self.init(source: node.attrs?.source, cells: (node.content ?? []).map(WordCell.init))
        }
    }
}

extension WordCell {
    fileprivate init(_ node: PageNode) {
        let attributes = node.attrs ?? PageNode.Attributes()
        self.init(
            // An unchanged cell sends its number and its size, since another one can now reach into its row.
            source: node.same ?? attributes.source, columns: max(1, attributes.colspan ?? 1),
            rows: max(1, attributes.rowspan ?? 1), widths: attributes.colwidth ?? [],
            isGap: attributes.kind == "gap",
            blocks: node.same == nil ? (node.content ?? []).compactMap(WordBlock.init) : nil
        )
    }
}

extension WordLayout {
    fileprivate init(_ attributes: PageNode.Attributes) {
        self.init(style: attributes.style)
        alignment = attributes.align
        lineHeight = attributes.line
        before = attributes.before
        after = attributes.after
        indent = attributes.indent
        firstLine = attributes.first
        list = attributes.list
        level = attributes.level
        startsPage = attributes.page
        text = attributes.text.map(WordTextStyle.init)
    }
}

extension WordKept {
    fileprivate init(_ attributes: PageNode.Attributes) {
        self.init(
            source: attributes.source, kind: attributes.kind.flatMap(Kind.init) ?? .other,
            label: attributes.label ?? ""
        )
    }
}

extension WordInline {
    init?(_ node: PageNode) {
        let style = WordTextStyle(node.marks ?? []), attributes = node.attrs ?? PageNode.Attributes()
        switch node.type {
        case "text":
            guard let text = node.text, !text.isEmpty else { return nil }
            self = .text(text, style)
        case "pause": self = .pause(attributes.kind.flatMap(WordBreak.init) ?? .line, style)
        case "picture":
            guard let media = attributes.media else { return nil }
            self = .picture(WordPicture(
                source: attributes.source, media: media, width: attributes.width ?? 0,
                height: attributes.height ?? 0, description: attributes.label ?? ""
            ), style)
        case "kept": self = .kept(WordKept(attributes), style)
        default: return nil
        }
    }

    /// Neighbours that look the same become one.
    static func joined(_ inlines: [WordInline]) -> [WordInline] {
        inlines.reduce(into: []) { all, inline in
            if case .text(let text, let style) = inline, case .text(let start, style)? = all.last {
                all[all.count - 1] = .text(start + text, style)
            } else {
                all.append(inline)
            }
        }
    }
}

extension WordTextStyle {
    fileprivate init(_ marks: [PageNode.Mark]) {
        self.init()
        for mark in marks {
            let attributes = mark.attrs ?? PageNode.MarkAttributes()
            switch mark.type {
            case "look": look = attributes.id
            case "link": link = attributes.value.map { WordLink($0, source: attributes.source) }
            case "comment": if let id = attributes.id { comments.append(id) }
            case "font": font = attributes.value
            case "size": size = attributes.size
            case "color": color = attributes.value
            case "highlight": highlight = attributes.value
            case "position": position = attributes.value
            case "strike": isStruck = attributes.on ?? true
            case "underline": underline = attributes.value ?? "single"
            case "italic": isItalic = attributes.on ?? true
            case "bold": isBold = attributes.on ?? true
            default: break
            }
        }
        comments.sort()
    }
}
