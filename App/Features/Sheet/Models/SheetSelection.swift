import FormulaCore
import SheetCore

/// The cells that the user has chosen.
struct SheetSelection: Hashable, Sendable {
    /// Where typing goes. Always inside of the range.
    private(set) var active = CellPosition(row: 0, column: 0)
    private(set) var range = CellRange(CellPosition(row: 0, column: 0))

    init() {}

    init(_ cell: CellPosition, in sheet: Sheet) { self.init(CellRange(cell), active: cell, in: sheet) }

    /// - Parameter active: nil for the first cell.
    init(_ range: CellRange, active: CellPosition? = nil, in sheet: Sheet) {
        self.range = Self.grown(range, in: sheet)
        let active = active ?? range.start
        self.active = sheet.merges.first { $0.contains(active) }?.start ?? active
    }

    var isOneCell: Bool { range.count == 1 }
    /// Whole rows and columns are chosen with a touch on their names.
    var isWhole: Bool { range.isWholeRows || range.isWholeColumns }

    /// Such as "B3", or the size of what is chosen.
    var title: String { isOneCell ? active.name : range.name }

    /// Merged cells are chosen as one.
    private static func grown(_ range: CellRange, in sheet: Sheet) -> CellRange {
        guard !range.isWholeRows, !range.isWholeColumns else { return range }
        let merges = sheet.merges
        var range = range, hasGrown = !merges.isEmpty
        while hasGrown {
            hasGrown = false
            for merged in merges where merged.overlap(range) != nil && !range.contains(merged) {
                range = range.union(merged)
                hasGrown = true
            }
        }
        return range
    }

    /// From the active cell to another one.
    func extended(to cell: CellPosition, in sheet: Sheet) -> SheetSelection {
        SheetSelection(CellRange(active, cell), active: active, in: sheet)
    }

    /// The next cell that can be seen.
    func moved(_ direction: Workbook.Direction, in sheet: Sheet, _ columns: SheetAxis, _ rows: SheetAxis)
        -> SheetSelection {
        let from = sheet.merges.first { $0.contains(active) } ?? CellRange(active)
        return SheetSelection(Self.next(from, active, direction, columns, rows), in: sheet)
    }

    /// Makes the area larger or smaller on the side that is not at the active cell.
    func resized(_ direction: Workbook.Direction, in sheet: Sheet, _ columns: SheetAxis, _ rows: SheetAxis)
        -> SheetSelection {
        let far = CellPosition(
            row: active.row - range.rows.lowerBound > range.rows.upperBound - active.row
                ? range.rows.lowerBound : range.rows.upperBound,
            column: active.column - range.columns.lowerBound > range.columns.upperBound - active.column
                ? range.columns.lowerBound : range.columns.upperBound
        )
        return extended(to: Self.next(CellRange(far), far, direction, columns, rows), in: sheet)
    }

    private static func next(
        _ from: CellRange, _ cell: CellPosition, _ direction: Workbook.Direction,
        _ columns: SheetAxis, _ rows: SheetAxis
    ) -> CellPosition {
        var next = cell
        switch direction {
        case .up: next.row = rows.firstShown(from: from.rows.lowerBound - 1, step: -1) ?? cell.row
        case .down: next.row = rows.firstShown(from: from.rows.upperBound + 1, step: 1) ?? cell.row
        case .left: next.column = columns.firstShown(from: from.columns.lowerBound - 1, step: -1) ?? cell.column
        case .right: next.column = columns.firstShown(from: from.columns.upperBound + 1, step: 1) ?? cell.column
        }
        return next
    }

    /// Return and Tab go through an area without leaving it.
    func advanced(_ direction: Workbook.Direction, in sheet: Sheet, _ columns: SheetAxis, _ rows: SheetAxis)
        -> SheetSelection {
        let own = sheet.merges.first { $0.contains(active) }
        guard !isOneCell, own != range, !isWhole else { return moved(direction, in: sheet, columns, rows) }
        let isVertical = direction == .up || direction == .down
        let step = direction == .up || direction == .left ? -1 : 1
        // All cells of the area in one line, column by column or row by row.
        let length = isVertical ? range.rows.count : range.columns.count
        let (row, column) = (active.row - range.rows.lowerBound, active.column - range.columns.lowerBound)
        var place = isVertical ? column * length + row : row * length + column, cell = active
        // Never longer than once around.
        for _ in 0..<min(range.count, 10_000) {
            place = (place + step + range.count) % range.count
            let (line, inside) = place.quotientAndRemainder(dividingBy: length)
            cell = CellPosition(
                row: range.rows.lowerBound + (isVertical ? inside : line),
                column: range.columns.lowerBound + (isVertical ? line : inside)
            )
            let isHidden = rows.size(of: cell.row) == 0 || columns.size(of: cell.column) == 0
            let isCovered = sheet.merges.contains { $0.contains(cell) && $0.start != cell }
            if !isHidden, !isCovered { break }
        }
        var new = self
        new.active = cell
        return new
    }
}
