import PDFCore

/// What a finger or a pencil does on a page.
enum PDFTool: String, CaseIterable, Identifiable {
    /// Touch something to change it.
    case select
    case highlight, underline, strikeout
    case pen, eraser
    case text, note
    case rectangle, ellipse, line, arrow
    case stamp, signature
    /// Removes something for good. Until the user confirms it, the areas are only marked.
    case blackOut

    var id: Self { self }

    var title: String {
        switch self {
        case .select: "Select"
        case .highlight: "Highlight"
        case .underline: "Underline"
        case .strikeout: "Strike through"
        case .pen: "Pen"
        case .eraser: "Eraser"
        case .text: "Text"
        case .note: "Note"
        case .rectangle: "Rectangle"
        case .ellipse: "Ellipse"
        case .line: "Line"
        case .arrow: "Arrow"
        case .stamp: "Stamp"
        case .signature: "Signature"
        case .blackOut: "Black out"
        }
    }

    var symbol: String {
        switch self {
        case .select: "hand.point.up.left"
        case .highlight: "highlighter"
        case .underline: "underline"
        case .strikeout: "strikethrough"
        case .pen: "pencil.tip"
        case .eraser: "eraser"
        case .text: "textformat"
        case .note: "note.text"
        case .rectangle: "rectangle"
        case .ellipse: "oval"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .stamp: "checkmark.seal"
        case .signature: "signature"
        case .blackOut: "eye.slash"
        }
    }

    /// What to do with it, for people who use it the first time.
    var hint: String {
        switch self {
        case .select: "Touch a mark to change it."
        case .highlight, .underline, .strikeout: "Drag over the words."
        case .pen: "Draw on the page. Two fingers move it."
        case .eraser: "Touch what should go away."
        case .text, .note, .stamp, .signature: "Touch the page where it should stand."
        case .rectangle, .ellipse, .line, .arrow: "Drag from one corner to the other."
        case .blackOut: "Drag over words, or around anything else. Nothing is removed before you confirm it."
        }
    }

    var marksWords: Bool { [.highlight, .underline, .strikeout, .blackOut].contains(self) }
    /// Also true for something that marks words, when the finger starts beside them.
    var isDragged: Bool { [.rectangle, .ellipse, .line, .arrow, .blackOut].contains(self) }
    var isPlaced: Bool { [.text, .note, .stamp, .signature].contains(self) }
    /// Whether it follows the finger. Then the page needs two fingers to move.
    var followsFinger: Bool { marksWords || isDragged || self == .pen || self == .eraser }
    var hasStyle: Bool { ![.select, .eraser, .blackOut].contains(self) }
    /// Whether the size belongs to letters. Otherwise it is the width of a line.
    var hasTextSize: Bool { self == .text }
    var hasLineWidth: Bool { [.pen, .rectangle, .ellipse, .line, .arrow].contains(self) }

    var defaultStyle: Style {
        switch self {
        case .highlight, .note: Style(color: .yellow, size: 1)
        case .underline: Style(color: .green, size: 1)
        case .strikeout, .stamp: Style(color: .red, size: 1)
        case .pen: Style(color: .blue, size: 2)
        case .text: Style(color: .black, size: 14)
        case .rectangle, .ellipse, .line, .arrow: Style(color: .red, size: 2)
        case .select, .eraser, .signature, .blackOut: Style(color: .black, size: 2)
        }
    }

    /// The words that most offices use. The user can type others.
    static let stamps = ["APPROVED", "RECEIVED", "DRAFT", "FINAL", "COPY", "CONFIDENTIAL"]

    struct Style: Codable, Equatable, Sendable {
        let color: PDFColor
        /// Of the letters or of the line.
        let size: Double
    }
}
