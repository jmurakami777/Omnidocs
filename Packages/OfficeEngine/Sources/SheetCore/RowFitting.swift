import FormulaCore

/// How high a text is. Only the app knows its fonts.
/// - Parameter width: nil when the text stays in one line.
public typealias TextHeight = @Sendable (_ text: String, _ look: CellLook, _ width: Double?) -> Double

extension Sheet {
    fileprivate func hasFixedHeight(_ row: Row) -> Bool { ["1", "true"].contains(row[attribute: "customHeight"]) }
}

extension Workbook {
    /// More rows would take too long.
    private static let mostFittedRows = 5_000
    /// Between the letters and the lines of a cell.
    public static let cellMargin = 2.0

    /// Makes rows as high as their texts, as Excel does it after each change. Rows with a height that somebody has
    /// chosen stay as they are.
    public mutating func fit(rows: ClosedRange<Int>, of id: Int, _ height: TextHeight) {
        guard let index = index(of: id) else { return }
        let sheet = sheets[index], standard = sheet.standardRowHeight, columns = sheet.columnAxis
        var fitted: [(row: Int, height: Double)] = []
        sheet.grid.forEachRow(in: rows) { number, row in
            guard fitted.count < Self.mostFittedRows, !sheet.hasFixedHeight(row), !sheet.isHidden(row) else { return }
            let needed = neededHeight(of: row, number, in: sheet, columns, height) ?? standard
            let new = max(standard, needed.rounded(.up)), old = sheet.height(of: row) ?? standard
            if abs(new - old) >= 1 { fitted.append((number, new)) }
        }
        for (row, height) in fitted {
            sheets[index].grid.changeRow(row) { row in
                row[attribute: "ht"] = height == standard ? nil : CSVWriter.text(of: min(height, Sheet.highestRow))
            }
        }
    }

    /// For files of other programs, which do not say how high their rows are.
    public mutating func fitUnknownRows(_ height: TextHeight) {
        for index in sheets.indices where sheets[index].kind == .cells {
            let sheet = sheets[index]
            // Excel notes the height of every row that is not as usual.
            var hasHeights = false
            sheet.grid.forEachRow { _, row in if row[attribute: "ht"] != nil { hasHeights = true } }
            let last = sheet.grid.extent.rows - 1
            if !hasHeights, last >= 0 { fit(rows: 0...last, of: sheet.id, height) }
        }
    }

    /// Nil: nothing in the row needs more than usual.
    private func neededHeight(
        of row: Row, _ number: Int, in sheet: Sheet, _ columns: SheetAxis, _ height: TextHeight
    ) -> Double? {
        var needed: Double?
        for cell in row.cells {
            let look = styles[look: cell.look]
            guard look.wraps || look.fontSize > styles[look: 0].fontSize else { continue }
            let position = CellPosition(row: number, column: cell.column)
            // As in Excel, merged cells do not count.
            if sheet.merges.contains(where: { $0.contains(position) }) { continue }
            let text = cell.isBlank ? "0" : shown(cell)
            let width = look.wraps ? max(columns.size(of: cell.column) - 2 * Self.cellMargin, 1) : nil
            needed = max(needed ?? 0, height(text, look, width) + Self.cellMargin)
        }
        return needed
    }
}
