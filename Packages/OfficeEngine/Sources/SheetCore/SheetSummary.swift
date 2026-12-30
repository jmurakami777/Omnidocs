import FormulaCore

/// What the chosen cells have together.
public struct SheetSummary: Equatable, Sendable {
    /// All cells that are not empty.
    public private(set) var count = 0
    public private(set) var numbers = 0
    public private(set) var sum = 0.0
    public private(set) var smallest: Double?
    public private(set) var largest: Double?
    /// Of the first number, so that the sum of prices looks like a price.
    public private(set) var format = NumberFormat.general

    public init() {}

    public var average: Double? { numbers > 0 ? sum / Double(numbers) : nil }

    fileprivate mutating func add(_ value: CellValue, _ format: @autoclosure () -> NumberFormat) {
        count += 1
        guard case .number(let number) = value else { return }
        if numbers == 0 { self.format = format() }
        numbers += 1
        sum += number
        smallest = min(smallest ?? number, number)
        largest = max(largest ?? number, number)
    }
}

extension Workbook {
    /// Hidden rows do not count, as in Excel.
    public func summary(of range: CellRange, in id: Int) throws -> SheetSummary {
        var summary = SheetSummary()
        guard let sheet = sheet(id) else { return summary }
        try sheet.grid.forEachRow(in: range.rows) { _, row in
            try Task.checkCancellation()
            guard !sheet.isHidden(row) else { return }
            for cell in row.cells where range.columns.contains(cell.column) && !cell.value.isEmpty {
                summary.add(cell.value, styles[look: cell.look].format)
            }
        }
        return summary
    }

    /// Which numbers somebody wants to add up, and where the sum belongs.
    /// - Parameter range: the chosen cells. For a single one, the numbers above it or to its left count.
    public func placeForSum(of range: CellRange, in id: Int) -> (numbers: CellRange, target: CellPosition)? {
        guard let grid = sheet(id)?.grid else { return nil }
        if range.count > 1 {
            let last = min(range.rows.upperBound, grid.extent.rows - 1), column = range.start.column
            guard last >= range.rows.lowerBound, last + 1 < CellPosition.rows else { return nil }
            let numbers = CellRange(rows: range.rows.lowerBound...last, columns: column...column)
            return (numbers, CellPosition(row: last + 1, column: column))
        }
        let cell = range.start
        func isNumber(_ row: Int, _ column: Int) -> Bool {
            if case .number? = grid[CellPosition(row: row, column: column)]?.value { true } else { false }
        }
        var first = cell.row
        while first > 0, isNumber(first - 1, cell.column) { first -= 1 }
        if first < cell.row {
            return (CellRange(rows: first...cell.row - 1, columns: cell.column...cell.column), cell)
        }
        first = cell.column
        while first > 0, isNumber(cell.row, first - 1) { first -= 1 }
        guard first < cell.column else { return nil }
        return (CellRange(rows: cell.row...cell.row, columns: first...cell.column - 1), cell)
    }

    public enum Direction: Sendable { case up, down, left, right }

    /// Where a block of filled cells ends, or the next one begins. Otherwise the edge of the sheet.
    public func edge(from cell: CellPosition, _ direction: Direction, in id: Int) -> CellPosition {
        guard let grid = sheet(id)?.grid else { return cell }
        let isVertical = direction == .up || direction == .down
        let step = direction == .down || direction == .right ? 1 : -1
        let start = isVertical ? cell.row : cell.column
        let last = step < 0 ? 0 : (isVertical ? CellPosition.rows : CellPosition.columns) - 1
        let filled = (isVertical ? grid.extent.rows : grid.extent.columns) - 1
        func position(_ place: Int) -> CellPosition {
            isVertical ? CellPosition(row: place, column: cell.column) : CellPosition(row: cell.row, column: place)
        }
        func isFilled(_ place: Int) -> Bool { grid[position(place)].map { !$0.isBlank } ?? false }
        guard start != last else { return cell }
        var place = step < 0 ? min(start + step, max(filled, 0)) : start + step
        if isFilled(start), isFilled(place) {
            while place != last, isFilled(place + step) { place += step }
            return position(place)
        }
        while place >= 0, place <= filled {
            if isFilled(place) { return position(place) }
            place += step
        }
        return position(last)
    }
}
