import Foundation

/// A picture of something in a PDF. Every reader shows it, also one that does not understand what it stands for.
public enum PDFLook: Hashable, Sendable {
    /// Everything inside `frame`.
    case mark(PDFMark)
    case field(PDFFieldLook)
    /// Text that can be found and copied, but not seen. The area is that of the page.
    case words([PDFWord], PDFArea)
    /// A picture file that takes the place of a page.
    case image(Data, PDFArea)

    /// The units are those of the page.
    public var area: PDFArea {
        switch self {
        case .mark(let mark): mark.frame
        case .field(let field): PDFArea(x: 0, y: 0, width: field.width, height: field.height)
        case .words(_, let area), .image(_, let area): area
        }
    }
}

/// A word that was recognised in a picture, and where it stands on the page.
public struct PDFWord: Hashable, Sendable {
    public let text: String
    /// Lower left, lower right, upper right and upper left corner, as the text runs.
    public let corners: [PDFPoint]

    public init(text: String, corners: [PDFPoint]) {
        self.text = text
        self.corners = corners
    }
}

/// How a form shows a value at one place.
public struct PDFFieldLook: Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        case text(String, isMultiline: Bool)
        case lines([String], chosen: Set<Int>)
        case button(isOn: Bool, isRound: Bool)
    }

    public let content: Content
    public let style: PDFFieldStyle
    public let width, height: Double

    public init(content: Content, style: PDFFieldStyle, width: Double, height: Double) {
        self.content = content
        self.style = style
        self.width = width
        self.height = height
    }
}

/// Draws pictures for a PDF.
public protocol PDFLookDrawing: Sendable {
    /// A PDF with one page for each picture. The page is as large as the area, and its lower left corner is 0, 0.
    func pages(with looks: [PDFLook]) throws -> Data
}

extension PDFMark {
    /// The area with everything that is drawn. A line needs some room for its width and its arrow.
    public var frame: PDFArea {
        guard case .line(_, _, let hasArrow) = content else { return area }
        return area.grown(by: lineWidth / 2 + (hasArrow ? arrowLength : 0) + 1)
    }

    public var arrowLength: Double { max(8, 4 * lineWidth) }
}

extension PDFField {
    /// What the form shows at a place, with a value that is not written yet.
    public func look(at place: Place, with value: PDFFieldValue) -> PDFFieldLook? {
        let content: PDFFieldLook.Content
        switch kind {
        case .text(let isMultiline, _): content = .text(value.text, isMultiline: isMultiline)
        case .date: content = .text(value.text, isMultiline: false)
        case .number(let format):
            let number = PDFNumberFormat.number(from: value.text)
            content = .text(number.map(format.text) ?? value.text, isMultiline: false)
        case .list(let options, _, _, isListBox: true):
            let chosen = options.indices.filter { value.isChosen(options[$0].value) }
            content = .lines(options.map(\.title), chosen: Set(chosen))
        case .list(let options, _, _, _):
            let title = options.first { value.isChosen($0.value) }?.title
            content = .text(title ?? value.text, isMultiline: false)
        case .checkbox, .radio:
            content = .button(isOn: place.choice.map(value.isChosen) ?? false, isRound: isRound)
        case .signature, .button: return nil
        }
        return PDFFieldLook(content: content, style: place.style, width: place.area.width, height: place.area.height)
    }

    private var isRound: Bool {
        if case .radio = kind { true } else { false }
    }
}
