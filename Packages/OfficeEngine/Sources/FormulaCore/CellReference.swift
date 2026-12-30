/// Cells as a formula names them, such as `Sheet!$A1:B$2`, `A:A` or `1:3`.
public struct CellReference: Hashable, Sendable {
    public struct Corner: Hashable, Sendable {
        /// Nil: all rows.
        public var row: Int?
        /// Nil: all columns.
        public var column: Int?
        public var isRowFixed = false
        public var isColumnFixed = false
    }

    /// Nil: the sheet of the formula.
    public var sheet: String?
    public var start: Corner
    /// Nil: a single cell.
    public var end: Corner?

    public init(sheet: String? = nil, start: Corner, end: Corner? = nil) {
        self.sheet = sheet
        self.start = start
        self.end = end
    }

    public init(_ range: CellRange, sheet: String? = nil, isFixed: Bool = false) {
        func corner(_ cell: CellPosition) -> Corner {
            Corner(
                row: range.isWholeColumns ? nil : cell.row, column: range.isWholeRows ? nil : cell.column,
                isRowFixed: isFixed && !range.isWholeColumns, isColumnFixed: isFixed && !range.isWholeRows
            )
        }
        self.init(sheet: sheet, start: corner(range.start), end: range.count == 1 ? nil : corner(range.end))
    }

    /// - Parameter text: only a reference, and nothing else.
    public init?(_ text: String) {
        let tokens = FormulaScanner.tokens(of: text)
        guard tokens.count == 1, case .reference(let reference) = tokens[0].kind else { return nil }
        self = reference
    }

    /// The cells, from the upper left to the lower right.
    public var range: CellRange {
        let end = end ?? start
        let rows = [start.row ?? 0, end.row ?? CellPosition.rows - 1].sorted()
        let columns = [start.column ?? 0, end.column ?? CellPosition.columns - 1].sorted()
        return CellRange(rows: rows[0]...rows[1], columns: columns[0]...columns[1])
    }

    public var text: String {
        let sheet = sheet.map { Self.quoted($0) + "!" } ?? ""
        return sheet + start.text + (end.map { ":" + $0.text } ?? "")
    }

    /// Names with other signs than letters and digits stand in quotation marks, and those that look like a cell.
    public static func quoted(_ sheet: String) -> String {
        let isPlain = sheet.unicodeScalars.allSatisfy { FormulaScanner.isNamePart($0) && $0 != "\\" && $0 != "?" }
        let first = sheet.unicodeScalars.first
        let isName = isPlain && first.map { FormulaScanner.isNameStart($0) } == true
        let looksLikeCell = Corner(sheet) != nil || looksLikeRowColumn(sheet)
        return isName && !looksLikeCell ? sheet : "'" + sheet.replacing("'", with: "''") + "'"
    }

    /// Such as "R1C1", the other way to name cells.
    private static func looksLikeRowColumn(_ text: String) -> Bool {
        text.wholeMatch(of: /[Rr][0-9]*([Cc][0-9]*)?|[Cc][0-9]*/) != nil
    }
}

extension CellReference.Corner {
    /// - Parameter name: such as "$B12". Whole rows and columns are none.
    init?(_ name: some StringProtocol) {
        var bytes = name.utf8.makeIterator(), next = bytes.next()
        func isDollar() -> Bool { next == 0x24 }
        isColumnFixed = isDollar()
        if isColumnFixed { next = bytes.next() }
        var column = 0, row = 0, letters = 0, digits = 0
        while let byte = next, (65...90).contains(byte & 0xDF), byte >= 65 {
            column = column * 26 + Int(byte & 0xDF) - 64
            letters += 1
            if letters > 3 { return nil }
            next = bytes.next()
        }
        isRowFixed = isDollar()
        if isRowFixed { next = bytes.next() }
        while let byte = next, (48...57).contains(byte) {
            if digits == 0, byte == 48 { return nil }
            row = row * 10 + Int(byte) - 48
            digits += 1
            if digits > 7 { return nil }
            next = bytes.next()
        }
        guard next == nil, letters > 0, digits > 0 else { return nil }
        guard column <= CellPosition.columns, row <= CellPosition.rows else { return nil }
        self.row = row - 1
        self.column = column - 1
    }

    var text: String {
        let column = column.map { (isColumnFixed ? "$" : "") + CellPosition.columnName($0) } ?? ""
        let row = row.map { (isRowFixed ? "$" : "") + String($0 + 1) } ?? ""
        return column + row
    }
}
