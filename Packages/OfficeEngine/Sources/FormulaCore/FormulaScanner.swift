/// Cuts a formula into its smallest parts. Everything has a token, also what this app cannot calculate, so that
/// a formula can be changed at one place and stay as it is at all others.
struct FormulaToken: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case number(Double)
        case text(String)
        case error(CellError)
        case reference(CellReference)
        /// Cells of another file, or of several sheets.
        case foreignReference
        /// `Sheet!#REF!`
        case lostReference
        /// A function when an opening bracket follows. Also names, TRUE and FALSE.
        case name(String, sheet: String?)
        /// `Table[Column]`, with everything in the brackets.
        case table(String, String)
        case sign(String)
        case space
        case unknown
    }

    let kind: Kind
    /// As it is written.
    let text: Substring
}

struct FormulaScanner {
    private let scalars: String.UnicodeScalarView
    private let source: String
    private var place: String.Index

    private init(_ text: String) {
        source = text
        scalars = text.unicodeScalars
        place = scalars.startIndex
    }

    /// - Parameter text: without the "=" in front.
    static func tokens(of text: String) -> [FormulaToken] {
        var scanner = FormulaScanner(text), tokens: [FormulaToken] = []
        while scanner.place < scanner.scalars.endIndex {
            let start = scanner.place, kind = scanner.next()
            tokens.append(FormulaToken(kind: kind, text: text[start..<scanner.place]))
        }
        return tokens
    }

    static func isNameStart(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "_" || scalar == "\\" || scalar.properties.isAlphabetic
    }

    static func isNamePart(_ scalar: Unicode.Scalar) -> Bool {
        isNameStart(scalar) || ("0"..."9").contains(scalar) || scalar == "." || scalar == "?"
            || scalar.properties.generalCategory == .nonspacingMark
    }

    // MARK: Steps

    private var current: Unicode.Scalar? { place < scalars.endIndex ? scalars[place] : nil }

    private func peek(_ distance: Int) -> Unicode.Scalar? {
        guard let index = scalars.index(place, offsetBy: distance, limitedBy: scalars.endIndex) else { return nil }
        return index < scalars.endIndex ? scalars[index] : nil
    }

    private mutating func step() { place = scalars.index(after: place) }

    private mutating func skip(while isPart: (Unicode.Scalar) -> Bool) {
        while let current, isPart(current) { step() }
    }

    private mutating func next() -> FormulaToken.Kind {
        guard let first = current else { return .unknown }
        switch first {
        case " ", "\n", "\r", "\t":
            skip { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" }
            return .space
        case "\"":
            return text()
        case "#":
            return error()
        case "'":
            return quotedSheet()
        case "[":
            return foreign()
        case "0"..."9", ".":
            return number()
        case "$":
            return word()
        case _ where Self.isNameStart(first):
            return word()
        case "<" where peek(1) == "=" || peek(1) == ">", ">" where peek(1) == "=":
            let sign = String(first) + String(peek(1) ?? "=")
            step()
            step()
            return .sign(sign)
        default:
            step()
            return "+-*/^&=<>%(),:;{}@!".unicodeScalars.contains(first) ? .sign(String(first)) : .unknown
        }
    }

    // MARK: Values

    /// The text between two signs. Two of them inside mean one.
    private mutating func between(_ sign: Unicode.Scalar) -> String? {
        var inside = String.UnicodeScalarView()
        step()
        while let scalar = current {
            step()
            if scalar == sign {
                guard current == sign else { return String(inside) }
                step()
            }
            inside.append(scalar)
        }
        return nil
    }

    private mutating func text() -> FormulaToken.Kind { between("\"").map(FormulaToken.Kind.text) ?? .unknown }

    private mutating func error() -> FormulaToken.Kind {
        let rest = source[place...]
        for error in CellError.allCases where rest.hasPrefix(error.rawValue) {
            place = scalars.index(place, offsetBy: error.rawValue.unicodeScalars.count)
            return error == .reference ? .lostReference : .error(error)
        }
        step()
        return .unknown
    }

    private mutating func number() -> FormulaToken.Kind {
        let start = place
        skip { ("0"..."9").contains($0) }
        // Whole rows: 1:3
        if current == ":", let area = rows(from: start, sheet: nil) { return area }
        if current == "." {
            step()
            skip { ("0"..."9").contains($0) }
        }
        if current == "e" || current == "E" {
            let isSigned = peek(1) == "+" || peek(1) == "-"
            if let digit = peek(isSigned ? 2 : 1), ("0"..."9").contains(digit) {
                step()
                step()
                skip { ("0"..."9").contains($0) }
            }
        }
        return NumberText.literal(source[start..<place]).map(FormulaToken.Kind.number) ?? .unknown
    }

    // MARK: Names and cells

    private mutating func word() -> FormulaToken.Kind {
        let start = place
        skip { Self.isNamePart($0) || $0 == "$" }
        // Several sheets: One:Three!A1
        if current == ":", let end = endOfName(after: scalars.index(after: place)), scalars[end] == "!" {
            place = end
            return foreignRest()
        }
        if current == "!" {
            let sheet = String(source[start..<place])
            step()
            return inSheet(sheet)
        }
        return cells(from: start, sheet: nil) ?? name(from: start, sheet: nil)
    }

    /// Only when at least one sign belongs to the name, and something follows.
    private func endOfName(after start: String.Index) -> String.Index? {
        var index = start
        while index < scalars.endIndex, Self.isNamePart(scalars[index]) { index = scalars.index(after: index) }
        return index > start && index < scalars.endIndex ? index : nil
    }

    private mutating func name(from start: String.Index, sheet: String?) -> FormulaToken.Kind {
        let name = String(source[start..<place])
        guard !name.contains("$"), !name.isEmpty else { return .unknown }
        guard current == "[", sheet == nil else { return .name(name, sheet: sheet) }
        let inside = scalars.index(after: place)
        guard skipBrackets() else { return .unknown }
        return .table(name, String(source[inside..<scalars.index(before: place)]))
    }

    /// The place is behind the first corner.
    private mutating func cells(from start: String.Index, sheet: String?) -> FormulaToken.Kind? {
        let word = source[start..<place]
        // A function can look like a cell: LOG10(
        if current == "(" { return nil }
        if let corner = CellReference.Corner(word) {
            let before = place
            if current == ":" {
                step()
                let second = place
                skip { Self.isNamePart($0) || $0 == "$" }
                if current != "(", current != "!", let end = CellReference.Corner(source[second..<place]) {
                    return .reference(CellReference(sheet: sheet, start: corner, end: end))
                }
                place = before
            }
            return .reference(CellReference(sheet: sheet, start: corner))
        }
        guard current == ":" else { return nil }
        return columns(word, sheet: sheet) ?? rows(from: start, sheet: sheet)
    }

    private mutating func columns(_ word: Substring, sheet: String?) -> FormulaToken.Kind? {
        guard let first = Self.column(word) else { return nil }
        let before = place
        step()
        let second = place
        skip { Self.isNamePart($0) || $0 == "$" }
        guard current != "(", current != "!", let last = Self.column(source[second..<place]) else {
            place = before
            return nil
        }
        return .reference(CellReference(sheet: sheet, start: first, end: last))
    }

    private mutating func rows(from start: String.Index, sheet: String?) -> FormulaToken.Kind? {
        guard let first = Self.row(source[start..<place]) else { return nil }
        let before = place
        step()
        let second = place
        skip { ("0"..."9").contains($0) || $0 == "$" }
        guard let last = Self.row(source[second..<place]) else {
            place = before
            return nil
        }
        return .reference(CellReference(sheet: sheet, start: first, end: last))
    }

    private static func column(_ word: Substring) -> CellReference.Corner? {
        guard let corner = CellReference.Corner(word + "1") else { return nil }
        guard word.utf8.allSatisfy({ $0 == 0x24 || $0 >= 65 }), !corner.isRowFixed else { return nil }
        return CellReference.Corner(row: nil, column: corner.column, isColumnFixed: corner.isColumnFixed)
    }

    private static func row(_ word: Substring) -> CellReference.Corner? {
        let isFixed = word.hasPrefix("$")
        guard let corner = CellReference.Corner("A" + word) else { return nil }
        return CellReference.Corner(row: corner.row, column: nil, isRowFixed: isFixed)
    }

    // MARK: Sheets

    private mutating func quotedSheet() -> FormulaToken.Kind {
        guard let sheet = between("'"), current == "!" else { return .unknown }
        // 'C:\Folder\[Book.xlsx]Sheet'!A1, and 'One:Three'!A1. No sheet has these signs in its name.
        if sheet.contains("[") || sheet.contains(":") { return foreignRest() }
        step()
        return inSheet(sheet)
    }

    /// The place is behind the "!".
    private mutating func inSheet(_ sheet: String) -> FormulaToken.Kind {
        if current == "#" { return error() }
        let start = place
        skip { Self.isNamePart($0) || $0 == "$" }
        return cells(from: start, sheet: sheet) ?? name(from: start, sheet: sheet)
    }

    /// `[1]Sheet!A1`, or `[1]!Name`. The place is at the first bracket.
    private mutating func foreign() -> FormulaToken.Kind {
        guard skipBrackets() else { return .unknown }
        skip { Self.isNamePart($0) || $0 == ":" }
        return current == "!" ? foreignRest() : .unknown
    }

    private mutating func foreignRest() -> FormulaToken.Kind {
        step()
        let kind = inSheet("")
        return kind == .unknown ? .unknown : .foreignReference
    }

    /// - Returns: whether all brackets are closed.
    private mutating func skipBrackets() -> Bool {
        var depth = 0
        while let scalar = current {
            step()
            switch scalar {
            // The next sign is part of the name of a column.
            case "'": if current != nil { step() }
            case "[": depth += 1
            case "]":
                depth -= 1
                if depth == 0 { return true }
            default: break
            }
        }
        return false
    }
}
