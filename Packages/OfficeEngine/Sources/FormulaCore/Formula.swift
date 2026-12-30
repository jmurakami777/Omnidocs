/// A formula that this app can calculate.
public indirect enum Formula: Equatable, Sendable {
    public enum Sign: String, Sendable {
        case plus = "+", minus = "-", times = "*", divided = "/", power = "^", join = "&"
        case equal = "=", different = "<>", less = "<", more = ">", atMost = "<=", atLeast = ">="
        /// Two ends of an area, of which one is calculated.
        case range = ":"
        /// The cells that belong to both.
        case overlap = " "
    }

    case value(CellValue)
    /// An argument with nothing between its commas.
    case nothing
    case reference(CellReference)
    case name(String, sheet: String?)
    case table(String, String)
    case negative(Formula)
    case positive(Formula)
    case percent(Formula)
    case pair(Sign, Formula, Formula)
    case call(String, [Formula])
    /// Rows of fixed values: {1,2;3,4}
    case list([[CellValue]])
    /// Brackets matter: Excel only rounds the outermost sum.
    case group(Formula)
}

/// Why a formula keeps the value that it has in the file.
public enum FormulaProblem: Error, Hashable, Sendable {
    /// A function that this app does not know.
    case function(String)
    /// Cells of another file, or of several sheets at once.
    case otherFile
    case notUnderstood
    /// For all cells of an area at once.
    case array
}

package struct FormulaParser {
    /// More brackets than Excel takes, and few enough for the memory that a background task has.
    private static let deepest = 100
    /// Signs in one formula. Each of them makes it deeper.
    private static let mostSigns = 1_000
    /// Excel takes 8,192 characters. In the file the names of new functions are longer.
    private static let mostCharacters = 16_384

    private let tokens: [FormulaToken]
    private var place = 0
    private var depth = 0
    private var signs = 0

    /// - Parameter text: without the "=" in front.
    package static func formula(_ text: String) throws(FormulaProblem) -> Formula {
        guard text.utf16.count <= mostCharacters else { throw .notUnderstood }
        var parser = FormulaParser(tokens: FormulaScanner.tokens(of: text))
        let formula = try parser.comparison()
        parser.skipSpace()
        guard parser.place == parser.tokens.count else { throw .notUnderstood }
        return formula
    }

    private init(tokens: [FormulaToken]) { self.tokens = tokens }

    // MARK: Tokens

    private var kind: FormulaToken.Kind? { place < tokens.count ? tokens[place].kind : nil }

    private mutating func skipSpace() { while kind == .space { place += 1 } }

    /// The next sign, if it is one of these.
    private mutating func take(_ signs: String...) -> String? {
        let before = place
        skipSpace()
        if case .sign(let sign) = kind, signs.contains(sign) {
            place += 1
            return sign
        }
        place = before
        return nil
    }

    private mutating func demand(_ sign: String) throws(FormulaProblem) {
        guard take(sign) != nil else { throw .notUnderstood }
    }

    /// - Parameter weight: more for signs that are calculated inside each other instead of one after the other.
    private mutating func count(_ weight: Int = 1) throws(FormulaProblem) {
        signs += weight
        guard signs <= Self.mostSigns else { throw .notUnderstood }
    }

    // MARK: Levels, from the weakest to the strongest

    private mutating func comparison() throws(FormulaProblem) -> Formula {
        depth += 1
        defer { depth -= 1 }
        guard depth < Self.deepest else { throw .notUnderstood }
        var left = try joined()
        while let sign = take("=", "<>", "<", ">", "<=", ">=") { left = try pair(sign, left, try joined()) }
        return left
    }

    private mutating func joined() throws(FormulaProblem) -> Formula {
        var left = try sum()
        while let sign = take("&") { left = try pair(sign, left, try sum()) }
        return left
    }

    private mutating func sum() throws(FormulaProblem) -> Formula {
        var left = try product()
        while let sign = take("+", "-") { left = try pair(sign, left, try product()) }
        return left
    }

    private mutating func product() throws(FormulaProblem) -> Formula {
        var left = try power()
        while let sign = take("*", "/") { left = try pair(sign, left, try power()) }
        return left
    }

    private mutating func power() throws(FormulaProblem) -> Formula {
        var left = try signed()
        while let sign = take("^") { left = try pair(sign, left, try signed()) }
        return left
    }

    private mutating func pair(
        _ sign: String, _ left: Formula, _ right: Formula
    ) throws(FormulaProblem) -> Formula {
        try count()
        return Formula.Sign(rawValue: sign).map { .pair($0, left, right) } ?? .nothing
    }

    /// Stronger than a power: -2^2 is 4 in Excel.
    private mutating func signed() throws(FormulaProblem) -> Formula {
        var signs: [String] = []
        while let sign = take("-", "+") {
            try count(10)
            signs.append(sign)
        }
        var formula = try overlap()
        while take("%") != nil {
            try count(10)
            formula = .percent(formula)
        }
        for sign in signs.reversed() { formula = sign == "-" ? .negative(formula) : .positive(formula) }
        return formula
    }

    private mutating func overlap() throws(FormulaProblem) -> Formula {
        var left = try area()
        // A space only means something between two areas.
        while kind == .space, startsArea(place + 1) {
            place += 1
            try count(10)
            left = .pair(.overlap, left, try area())
        }
        return left
    }

    private func startsArea(_ place: Int) -> Bool {
        guard place < tokens.count else { return false }
        switch tokens[place].kind {
        case .reference, .name, .table, .sign("("): return true
        default: return false
        }
    }

    private mutating func area() throws(FormulaProblem) -> Formula {
        var left = try single()
        while kind == .sign(":") {
            place += 1
            try count(10)
            left = .pair(.range, left, try single())
        }
        return left
    }

    // MARK: Single parts

    private mutating func single() throws(FormulaProblem) -> Formula {
        skipSpace()
        guard let kind else { throw .notUnderstood }
        place += 1
        switch kind {
        case .number(let number): return .value(.number(number))
        case .text(let text): return .value(.text(text))
        case .error(let error): return .value(.error(error))
        case .lostReference: return .value(.error(.reference))
        case .reference(let reference): return .reference(reference)
        case .foreignReference: throw .otherFile
        case .table(let name, let part): return .table(name, part)
        case .sign("("):
            let inside = try comparison()
            try demand(")")
            return .group(inside)
        case .sign("{"): return try list()
        case .name(let name, let sheet): return try named(name, sheet)
        case .sign, .space, .unknown: throw .notUnderstood
        }
    }

    private mutating func named(_ name: String, _ sheet: String?) throws(FormulaProblem) -> Formula {
        if self.kind == .sign("("), sheet == nil {
            place += 1
            return .call(Self.plain(name), try arguments())
        }
        switch name.uppercased() {
        case "TRUE" where sheet == nil: return .value(.bool(true))
        case "FALSE" where sheet == nil: return .value(.bool(false))
        default: return .name(name, sheet: sheet)
        }
    }

    /// Excel marks functions that older versions did not have.
    private static func plain(_ name: String) -> String {
        var name = name.uppercased()
        for mark in ["_XLFN.", "_XLWS."] where name.hasPrefix(mark) { name.removeFirst(mark.count) }
        return name
    }

    private mutating func arguments() throws(FormulaProblem) -> [Formula] {
        if take(")") != nil { return [] }
        var arguments: [Formula] = []
        while true {
            let before = place
            if take(",", ")") != nil {
                place = before
                arguments.append(.nothing)
            } else {
                arguments.append(try comparison())
            }
            if take(")") != nil { return arguments }
            try demand(",")
        }
    }

    private mutating func list() throws(FormulaProblem) -> Formula {
        var rows: [[CellValue]] = [[]]
        while true {
            let isNegative = take("-") != nil
            rows[rows.count - 1].append(try fixed(isNegative))
            guard let sign = take(",", ";", "}") else { throw .notUnderstood }
            if sign == ";" { rows.append([]) }
            if sign == "}" { break }
        }
        guard rows.allSatisfy({ $0.count == rows[0].count }) else { throw .notUnderstood }
        return .list(rows)
    }

    private mutating func fixed(_ isNegative: Bool) throws(FormulaProblem) -> CellValue {
        skipSpace()
        let kind = kind
        place += 1
        switch kind {
        case .number(let number): return .number(isNegative ? -number : number)
        case .text(let text) where !isNegative: return .text(text)
        case .error(let error) where !isNegative: return .error(error)
        case .name(let name, nil) where !isNegative && ["TRUE", "FALSE"].contains(name.uppercased()):
            return .bool(name.uppercased() == "TRUE")
        default: throw .notUnderstood
        }
    }
}
