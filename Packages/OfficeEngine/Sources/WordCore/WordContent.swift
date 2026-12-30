/// The text of a Word file in the form that the editor works with.
///
/// `source` is the number of the original element in `WordSources`. That way everything that OmniDocs does not know
/// can be written back.
public enum WordBlock: Equatable, Sendable {
    case paragraph(WordParagraph)
    case table(WordTable)
    /// Something around other blocks, such as a content control.
    case group(source: Int, blocks: [WordBlock])
    /// Something that is only shown.
    case kept(WordKept)
    /// The editor has not changed this block.
    case same(Int)
}

public struct WordParagraph: Equatable, Sendable {
    public var source: Int?
    public var layout: WordLayout
    public var inlines: [WordInline]
    /// The number of the section that ends with this paragraph.
    public var section: Int?

    public init(
        source: Int? = nil, layout: WordLayout = WordLayout(), inlines: [WordInline] = [], section: Int? = nil
    ) {
        self.source = source
        self.layout = layout
        self.inlines = inlines
        self.section = section
    }
}

/// What belongs to a paragraph as a whole. All lengths in points. Nil: as the style wants it.
public struct WordLayout: Equatable, Sendable {
    public enum Alignment: String, Codable, Sendable {
        case left, center, right, justify
    }

    public var style: String?
    public var alignment: Alignment?
    /// Times the usual height of a line.
    public var lineHeight: Double?
    public var before: Double?
    public var after: Double?
    public var indent: Double?
    /// More than the other lines. Negative when the first line begins further to the left.
    public var firstLine: Double?
    /// The list that the paragraph belongs to. Empty: none, although the style wants one.
    public var list: String?
    public var level: Int?
    public var startsPage: Bool?
    /// The look of text that somebody writes into it when it is empty.
    public var text: WordTextStyle?

    public init(style: String? = nil) {
        self.style = style
    }
}

/// What stands inside a paragraph.
public enum WordInline: Equatable, Sendable {
    case text(String, WordTextStyle)
    case pause(WordBreak, WordTextStyle)
    case picture(WordPicture, WordTextStyle)
    case kept(WordKept, WordTextStyle)

    public var style: WordTextStyle {
        get {
            switch self {
            case .text(_, let style), .pause(_, let style), .picture(_, let style), .kept(_, let style): style
            }
        }
        set {
            self = switch self {
            case .text(let text, _): .text(text, newValue)
            case .pause(let kind, _): .pause(kind, newValue)
            case .picture(let picture, _): .picture(picture, newValue)
            case .kept(let kept, _): .kept(kept, newValue)
            }
        }
    }
}

public enum WordBreak: String, Codable, Sendable {
    case line, page, column
}

/// How text looks. Nil: as the style wants it.
public struct WordTextStyle: Equatable, Sendable {
    public var isBold: Bool?
    public var isItalic: Bool?
    /// Word's name for the kind of line, such as "single", or "none".
    public var underline: String?
    public var isStruck: Bool?
    /// "superscript", "subscript" or "baseline".
    public var position: String?
    /// Six digits such as "FF0000", or "auto".
    public var color: String?
    /// One of Word's names such as "yellow", or any other color as "#FFE599".
    public var highlight: String?
    public var size: Double?
    public var font: String?
    public var link: WordLink?
    public var comments: [Int] = []
    /// The number of the original properties when they contain more than all of the above.
    public var look: Int?

    public init() {}
}

public struct WordLink: Equatable, Sendable {
    /// "https://...", or "#name" for a place in the same file.
    public var address: String
    /// The number of the original element.
    public var source: Int?

    public init(_ address: String, source: Int? = nil) {
        self.address = address
        self.source = source
    }

    /// Only with characters that an address may contain. Word refuses a file with others.
    var target: String {
        let refused = Set("\"<>\\^`{|}".utf8), digits = Array("0123456789ABCDEF")
        return address.utf8.reduce(into: "") { text, byte in
            if byte > 0x20, byte < 0x7F, !refused.contains(byte) {
                text.unicodeScalars.append(UnicodeScalar(byte))
            } else {
                text += "%" + String([digits[Int(byte >> 4)], digits[Int(byte & 15)]])
            }
        }
    }
}

public struct WordPicture: Equatable, Sendable {
    /// Nil for a new one.
    public var source: Int?
    /// The part of the file with the picture, or the name under which the app has added a new one.
    public var media: String
    public var width: Double
    public var height: Double
    /// Describes the picture for people who cannot see it.
    public var description: String

    public init(source: Int? = nil, media: String, width: Double, height: Double, description: String = "") {
        self.source = source
        self.media = media
        self.width = width
        self.height = height
        self.description = description
    }
}

/// Something that OmniDocs shows, but does not change.
public struct WordKept: Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case field, inserted, deleted, equation, note, shape, control, symbol, contents, other
        /// The number of the page. The only one that the editor can add.
        case pageNumber
        /// How many pages there are.
        case pageCount
    }

    /// Nil for a new one.
    public var source: Int?
    public var kind: Kind
    public var label: String

    public init(source: Int? = nil, kind: Kind, label: String) {
        self.source = source
        self.kind = kind
        self.label = label
    }
}

public struct WordTable: Equatable, Sendable {
    public var source: Int?
    public var rows: [WordRow]

    public init(source: Int? = nil, rows: [WordRow]) {
        self.source = source
        self.rows = rows
    }
}

public struct WordRow: Equatable, Sendable {
    public var source: Int?
    /// Nil: the editor has not changed this row.
    public var cells: [WordCell]?

    public init(source: Int? = nil, cells: [WordCell]?) {
        self.source = source
        self.cells = cells
    }
}

public struct WordCell: Equatable, Sendable {
    public var source: Int?
    public var columns: Int
    public var rows: Int
    /// The width of each column in points. Empty, or 0: unknown.
    public var widths: [Double]
    /// Room at the side of a row that is shorter than the others. It has no lines and belongs to no cell.
    public var isGap: Bool
    /// Nil: the editor has not changed what is inside.
    public var blocks: [WordBlock]?

    public init(
        source: Int? = nil, columns: Int = 1, rows: Int = 1, widths: [Double] = [], isGap: Bool = false,
        blocks: [WordBlock]?
    ) {
        self.source = source
        self.columns = columns
        self.rows = rows
        self.widths = widths
        self.isGap = isGap
        self.blocks = blocks
    }
}
