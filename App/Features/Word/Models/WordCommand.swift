import Foundation

/// What a button does with the text. The names are those in `editor.js`.
struct WordCommand: Equatable, Sendable, Encodable {
    enum Value: Equatable, Sendable, Encodable {
        case text(String)
        case number(Double)
        /// A value that is nil goes back to the style.
        case values([String: Value])
        case nothing

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let text): try container.encode(text)
            case .number(let number): try container.encode(number)
            case .values(let values): try container.encode(values)
            case .nothing: try container.encodeNil()
            }
        }

        init(_ text: String?) { self = text.map(Value.text) ?? .nothing }
        init(_ number: Double?) { self = number.map(Value.number) ?? .nothing }
    }

    let name: String
    let values: [Value]

    init(_ name: String, _ values: Value...) {
        self.name = name
        self.values = values
    }
}

// MARK: Text

extension WordCommand {
    enum Mark: String, CaseIterable, Sendable { case bold, italic, underline, strike }

    static func toggle(_ mark: Mark) -> WordCommand { WordCommand("toggle", .text(mark.rawValue)) }

    enum Position: String, Sendable { case superscript, `subscript` }

    static func toggle(_ position: Position) -> WordCommand { WordCommand("position", .text(position.rawValue)) }

    /// Nil, here and below: as the style wants it.
    static func font(_ name: String?) -> WordCommand { WordCommand("font", Value(name)) }
    static func size(_ points: Double?) -> WordCommand { WordCommand("size", Value(points)) }
    /// - Parameter hex: such as "C00000".
    static func color(_ hex: String?) -> WordCommand { WordCommand("color", Value(hex)) }
    /// - Parameter name: that of Word, such as "yellow".
    static func highlight(_ name: String?) -> WordCommand { WordCommand("highlight", Value(name)) }
    static let clear = WordCommand("clear")
}

// MARK: Paragraphs

extension WordCommand {
    enum Alignment: String, CaseIterable, Sendable { case left, center, right, justify }

    static func style(_ id: String) -> WordCommand { WordCommand("style", .text(id)) }
    static func align(_ alignment: Alignment) -> WordCommand {
        WordCommand("layout", .values(["align": .text(alignment.rawValue)]))
    }
    /// - Parameter lines: 1 for single spacing.
    static func lineHeight(_ lines: Double?) -> WordCommand { WordCommand("layout", .values(["line": Value(lines)])) }
    /// Room above and below a paragraph, in points.
    static func spaceAbove(_ points: Double) -> WordCommand {
        WordCommand("layout", .values(["before": .number(points)]))
    }
    static func spaceBelow(_ points: Double) -> WordCommand {
        WordCommand("layout", .values(["after": .number(points)]))
    }
    /// - Parameter steps: 1 to the right, -1 to the left.
    static func indent(_ steps: Int) -> WordCommand { WordCommand("indent", .number(Double(steps))) }

    enum List: String, CaseIterable, Sendable { case bullet, number, outline }

    static func list(_ list: List) -> WordCommand { WordCommand("list", .text(list.rawValue)) }
}

// MARK: Things to insert

extension WordCommand {
    static let newPage = WordCommand("break", .text("page"))
    static let pageNumber = WordCommand("pageNumber")
    static func table(rows: Int, columns: Int) -> WordCommand {
        WordCommand("table", .number(Double(rows)), .number(Double(columns)))
    }
    /// - Parameters:
    ///   - name: that of the added picture, as `WordEdits.media` has it.
    ///   - width: in points, as is the height.
    static func picture(_ name: String, width: Double, height: Double) -> WordCommand {
        WordCommand("picture", .text(name), .number(width), .number(height))
    }
    static func pictureSize(width: Double, height: Double) -> WordCommand {
        WordCommand("pictureSize", .number(width), .number(height))
    }
    static func pictureLabel(_ label: String) -> WordCommand { WordCommand("pictureLabel", .text(label)) }
    /// - Parameters:
    ///   - address: empty takes the link away.
    ///   - text: what appears when nothing is selected.
    static func link(_ address: String, text: String = "") -> WordCommand {
        WordCommand("link", .text(address), .text(text))
    }

    static func addComment(_ id: Int) -> WordCommand { WordCommand("addComment", .number(Double(id))) }
    static func removeComment(_ id: Int) -> WordCommand { WordCommand("removeComment", .number(Double(id))) }
    static func showComment(_ id: Int) -> WordCommand { WordCommand("showComment", .number(Double(id))) }
}

// MARK: Tables

extension WordCommand {
    static let addRowAbove = WordCommand("addRowBefore")
    static let addRowBelow = WordCommand("addRowAfter")
    static let addColumnLeft = WordCommand("addColumnBefore")
    static let addColumnRight = WordCommand("addColumnAfter")
    static let deleteRow = WordCommand("deleteRow")
    static let deleteColumn = WordCommand("deleteColumn")
    static let deleteTable = WordCommand("deleteTable")
    static let mergeCells = WordCommand("mergeCells")
    static let mergeRight = WordCommand("mergeRight")
    static let mergeDown = WordCommand("mergeDown")
    static let splitCell = WordCommand("splitCell")
}

// MARK: Everything else

extension WordCommand {
    static let undo = WordCommand("undo")
    static let redo = WordCommand("redo")
    static let selectAll = WordCommand("selectAll")
    static let deleteSelection = WordCommand("deleteSelection")
    /// The place that the search shows.
    static func replace(with text: String) -> WordCommand { WordCommand("replace", .text(text)) }
    static func replaceAll(with text: String) -> WordCommand { WordCommand("replaceAll", .text(text)) }
}
