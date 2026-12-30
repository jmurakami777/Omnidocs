import Foundation

/// The cells that a formula can see.
public protocol CellSource {
    func sheet(named name: String) -> Int?
    func value(_ sheet: Int, _ cell: CellPosition) -> CellValue
    /// Every cell of a range that is not empty, row by row.
    func forEach(_ sheet: Int, in range: CellRange, _ body: (CellPosition, CellValue) throws -> Void) rethrows
    /// The number of rows and columns up to the last cell with a value.
    func extent(_ sheet: Int) -> (rows: Int, columns: Int)
    func isFormula(_ sheet: Int, _ cell: CellPosition) -> Bool
    /// For `SUBTOTAL`, which leaves out its own kind and what a filter hides.
    func isSubtotal(_ sheet: Int, _ cell: CellPosition) -> Bool
    func isHidden(_ sheet: Int, row: Int, byFilterOnly: Bool) -> Bool
    /// What a name stands for. The name of a sheet comes first.
    func definition(_ name: String, sheet: Int) -> Formula?
    /// - Parameter part: what stands in the brackets.
    func table(_ name: String, part: String, sheet: Int, row: Int) -> CellArea?
}

public struct CellArea: Hashable, Sendable {
    public let sheet: Int
    public let range: CellRange

    public init(sheet: Int, range: CellRange) {
        self.sheet = sheet
        self.range = range
    }
}

/// Values in rows and columns that stand nowhere in a sheet.
struct ValueTable: Equatable, Sendable {
    let rows: Int
    let columns: Int
    var values: [CellValue]

    init(rows: Int, columns: Int, values: [CellValue]) {
        self.rows = rows
        self.columns = columns
        self.values = values
    }

    /// A single row or column is repeated. Everything else outside is missing.
    func value(_ row: Int, _ column: Int) -> CellValue {
        let row = rows == 1 ? 0 : row, column = columns == 1 ? 0 : column
        return row < rows && column < columns ? values[row * columns + column] : .error(.missing)
    }
}

/// What a part of a formula results in.
enum Operand {
    case value(CellValue)
    case area(CellArea)
    case table(ValueTable)
    /// An argument that is there, but empty.
    case nothing
}

/// Everything that stays the same while one formula is calculated.
struct CalculationContext {
    let source: any CellSource
    let sheet: Int
    let cell: CellPosition
    let now: Double
    let cache: LookupCache
    var date1904 = false
}

/// Cells of an area or a table, counted from its own corner.
struct CellBlock {
    private enum Content {
        case area(CellArea, any CellSource)
        case table(ValueTable)
    }

    private let content: Content
    let rows: Int
    let columns: Int
    /// Everything below and to the right is empty.
    let usedRows: Int
    let usedColumns: Int

    init(_ area: CellArea, _ source: any CellSource) {
        content = .area(area, source)
        (rows, columns) = (area.range.rows.count, area.range.columns.count)
        let extent = source.extent(area.sheet)
        usedRows = max(0, min(rows, extent.rows - area.range.rows.lowerBound))
        usedColumns = max(0, min(columns, extent.columns - area.range.columns.lowerBound))
    }

    init(_ table: ValueTable) {
        content = .table(table)
        (rows, columns) = (table.rows, table.columns)
        (usedRows, usedColumns) = (rows, columns)
    }

    var area: CellArea? {
        if case .area(let area, _) = content { area } else { nil }
    }

    subscript(row: Int, column: Int) -> CellValue {
        switch content {
        case .table(let table):
            return table.value(row, column)
        case .area(let area, let source):
            let start = area.range.start
            return source.value(area.sheet, CellPosition(row: start.row + row, column: start.column + column))
        }
    }

    /// Some rows and columns of it.
    func part(rows: Range<Int>, columns: Range<Int>) -> Operand {
        switch content {
        case .area(let area, _):
            let start = area.range.start
            let first = CellPosition(row: start.row + rows.lowerBound, column: start.column + columns.lowerBound)
            let last = CellPosition(row: start.row + rows.upperBound - 1, column: start.column + columns.upperBound - 1)
            return .area(CellArea(sheet: area.sheet, range: CellRange(first, last)))
        case .table(let table):
            var values: [CellValue] = []
            for row in rows { for column in columns { values.append(table.value(row, column)) } }
            return .table(ValueTable(rows: rows.count, columns: columns.count, values: values))
        }
    }

    func row(_ row: Int) -> CellBlock { block(part(rows: row..<row + 1, columns: 0..<columns)) }
    func column(_ column: Int) -> CellBlock { block(part(rows: 0..<rows, columns: column..<column + 1)) }

    private func block(_ part: Operand) -> CellBlock {
        switch (part, content) {
        case (.area(let area), .area(_, let source)): CellBlock(area, source)
        case (.table(let table), _): CellBlock(table)
        default: self
        }
    }

    /// A single row or column as a list.
    subscript(index: Int) -> CellValue { columns == 1 ? self[index, 0] : self[0, index] }
    var usedCount: Int { columns == 1 ? usedRows : usedColumns }
    var isLine: Bool { rows == 1 || columns == 1 }

    /// Everything that is not empty.
    func forEach(_ body: (CellValue) throws -> Void) rethrows {
        switch content {
        case .table(let table): for value in table.values where !value.isEmpty { try body(value) }
        case .area(let area, let source): try source.forEach(area.sheet, in: area.range) { try body($1) }
        }
    }
}

/// Finds a value in a long list without looking at every cell again for the next formula.
final class LookupCache {
    private var places: [CellArea: [CellValue: Int]] = [:]
    private static let shortest = 32

    /// - Returns: nil inside when the value is not there. Nil: the list is too short to be worth it.
    func first(_ value: CellValue, in block: CellBlock) -> Int?? {
        guard let area = block.area, block.usedCount > Self.shortest else { return nil }
        if let known = places[area] { return .some(known[Self.key(value)]) }
        var new: [CellValue: Int] = [:]
        for index in 0..<block.usedCount {
            let key = Self.key(block[index])
            if new[key] == nil { new[key] = index }
        }
        places[area] = new
        return .some(new[Self.key(value)])
    }

    private static func key(_ value: CellValue) -> CellValue {
        switch value {
        case .number(let number): .number(number.rounded15)
        case .text(let text): .text(text.folded)
        default: value
        }
    }
}
