/// A place in a sheet. Both numbers begin with 0.
public struct CellPosition: Hashable, Comparable, Sendable {
    public static let rows = 1_048_576
    public static let columns = 16_384

    public var row: Int
    public var column: Int

    public init(row: Int, column: Int) {
        self.row = row
        self.column = column
    }

    /// - Parameter name: such as "B12".
    public init?(_ name: String) {
        let corner = CellReference.Corner(name)
        guard let row = corner?.row, let column = corner?.column else { return nil }
        self.init(row: row, column: column)
    }

    public var name: String { Self.columnName(column) + String(row + 1) }

    public static func columnName(_ column: Int) -> String {
        var name = "", rest = column + 1
        while rest > 0 {
            // From A to Z.
            name = String(Character(Unicode.Scalar(UInt8(65 + (rest - 1) % 26)))) + name
            rest = (rest - 1) / 26
        }
        return name
    }

    public static func < (left: CellPosition, right: CellPosition) -> Bool {
        (left.row, left.column) < (right.row, right.column)
    }
}

/// Cells next to each other. Both ends belong to it.
public struct CellRange: Hashable, Sendable {
    public var rows: ClosedRange<Int>
    public var columns: ClosedRange<Int>

    public init(rows: ClosedRange<Int>, columns: ClosedRange<Int>) {
        self.rows = rows
        self.columns = columns
    }

    public init(_ cell: CellPosition) {
        self.init(rows: cell.row...cell.row, columns: cell.column...cell.column)
    }

    /// The smallest one with both cells.
    public init(_ first: CellPosition, _ second: CellPosition) {
        rows = min(first.row, second.row)...max(first.row, second.row)
        columns = min(first.column, second.column)...max(first.column, second.column)
    }

    /// - Parameter name: such as "A1:C5", "B2", "A:C" or "1:3".
    public init?(_ name: String) {
        guard let reference = CellReference(name), reference.sheet == nil else { return nil }
        self = reference.range
    }

    public var name: String {
        if isWholeColumns {
            return CellPosition.columnName(columns.lowerBound) + ":" + CellPosition.columnName(columns.upperBound)
        }
        if isWholeRows { return "\(rows.lowerBound + 1):\(rows.upperBound + 1)" }
        return count == 1 ? start.name : start.name + ":" + end.name
    }

    public var start: CellPosition { CellPosition(row: rows.lowerBound, column: columns.lowerBound) }
    public var end: CellPosition { CellPosition(row: rows.upperBound, column: columns.upperBound) }
    public var count: Int { rows.count * columns.count }
    public var isWholeColumns: Bool { rows.count == CellPosition.rows }
    public var isWholeRows: Bool { columns.count == CellPosition.columns }

    public func contains(_ cell: CellPosition) -> Bool { rows.contains(cell.row) && columns.contains(cell.column) }

    public func contains(_ other: CellRange) -> Bool {
        rows.lowerBound <= other.rows.lowerBound && other.rows.upperBound <= rows.upperBound
            && columns.lowerBound <= other.columns.lowerBound && other.columns.upperBound <= columns.upperBound
    }

    public func overlap(_ other: CellRange) -> CellRange? {
        guard rows.overlaps(other.rows), columns.overlaps(other.columns) else { return nil }
        return CellRange(rows: rows.clamped(to: other.rows), columns: columns.clamped(to: other.columns))
    }

    public func union(_ other: CellRange) -> CellRange {
        CellRange(
            CellPosition(row: min(start.row, other.start.row), column: min(start.column, other.start.column)),
            CellPosition(row: max(end.row, other.end.row), column: max(end.column, other.end.column))
        )
    }
}
