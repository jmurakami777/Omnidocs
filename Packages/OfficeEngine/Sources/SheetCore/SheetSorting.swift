import FormulaCore

extension Workbook {
    public struct SortKey: Hashable, Sendable {
        public var column: Int
        public var isDescending: Bool

        public init(column: Int, isDescending: Bool = false) {
            self.column = column
            self.isDescending = isDescending
        }
    }

    /// The filled cells around a cell, which is what somebody means who has chosen only one.
    public func area(around cell: CellPosition, of id: Int) -> CellRange {
        guard let grid = sheet(id)?.grid else { return CellRange(cell) }
        func isFilled(_ range: CellRange) -> Bool {
            var isFilled = false
            grid.forEachCell(in: range) { _, cell in if !cell.isBlank { isFilled = true } }
            return isFilled
        }
        func wide(_ area: CellRange) -> ClosedRange<Int> {
            max(0, area.columns.lowerBound - 1)...min(area.columns.upperBound + 1, CellPosition.columns - 1)
        }
        func high(_ area: CellRange) -> ClosedRange<Int> {
            max(0, area.rows.lowerBound - 1)...min(area.rows.upperBound + 1, CellPosition.rows - 1)
        }
        var area = CellRange(cell), old = area
        // Each direction as far as it goes. Otherwise a long list would be looked through once for each of its rows.
        // The strips are one cell longer on both sides, because corners count, as in Excel.
        repeat {
            old = area
            while case let row = high(area).lowerBound, row < area.rows.lowerBound,
                isFilled(CellRange(rows: row...row, columns: wide(area))) { area.rows = row...area.rows.upperBound }
            while case let row = high(area).upperBound, row > area.rows.upperBound,
                isFilled(CellRange(rows: row...row, columns: wide(area))) { area.rows = area.rows.lowerBound...row }
            while case let column = wide(area).lowerBound, column < area.columns.lowerBound,
                isFilled(CellRange(rows: high(area), columns: column...column)) {
                area.columns = column...area.columns.upperBound
            }
            while case let column = wide(area).upperBound, column > area.columns.upperBound,
                isFilled(CellRange(rows: high(area), columns: column...column)) {
                area.columns = area.columns.lowerBound...column
            }
        } while area != old
        return area
    }

    /// Whether the first row looks like titles: only texts above something else.
    public func hasTitles(_ range: CellRange, of id: Int) -> Bool {
        guard let grid = sheet(id)?.grid, range.rows.count > 1 else { return false }
        var isOnlyText = true, isDifferent = false
        for column in range.columns.prefix(200) {
            let first = grid[CellPosition(row: range.rows.lowerBound, column: column)]
            let second = grid[CellPosition(row: range.rows.lowerBound + 1, column: column)]
            guard let first, !first.isBlank else { continue }
            guard case .text = first.value else {
                isOnlyText = false
                continue
            }
            if case .text? = second?.value { isDifferent = isDifferent || first.look != second?.look } else {
                isDifferent = true
            }
        }
        return isOnlyText && isDifferent
    }

    /// Whole rows of the area change their places. Empty cells come last, whatever the order.
    public mutating func sort(_ range: CellRange, by keys: [SortKey], hasTitles: Bool, of id: Int) throws {
        guard let index = index(of: id), !keys.isEmpty else { return }
        let sheet = sheets[index], end = min(range.rows.upperBound, max(0, sheet.grid.extent.rows - 1))
        let start = range.rows.lowerBound + (hasTitles ? 1 : 0)
        guard start < end else { throw SheetProblem.nothingToSort }
        let area = CellRange(rows: start...end, columns: range.columns)
        try demandFree([area], in: sheet)
        guard !sheet.merges.contains(where: { $0.overlap(area) != nil }) else { throw SheetProblem.mergedCells }
        guard !sheet.arrays.contains(where: { $0.overlap(area) != nil }) else { throw SheetProblem.partOfArray }
        guard !sheet.comments.keys.contains(where: area.contains) else { throw SheetProblem.commentsInTheWay }
        // What a filter hides stays where it is.
        let rows = area.rows.filter { !sheet.isHidden(row: $0) }
        let values = rows.map { row in
            keys.map { sheet.grid[CellPosition(row: row, column: $0.column)]?.value ?? .empty }
        }
        try Task.checkCancellation()
        let order = rows.indices.sorted { one, other in
            for (place, key) in keys.enumerated() {
                let order = Self.order(values[one][place], values[other][place], isDescending: key.isDescending)
                if order != 0 { return order < 0 }
            }
            return one < other
        }
        for (place, old) in order.enumerated() where place != old {
            let target = rows[place], source = rows[old]
            let cells = (sheet.grid[row: source]?.cells ?? []).filter { area.columns.contains($0.column) }
            sheets[index].grid.changeRow(target) { row in
                let others = row.cells.filter { !area.columns.contains($0.column) }
                let moved = cells.map { $0.copied(rows: target - source, columns: 0, in: sheet.name) }
                row.cells = (others + moved).sorted { $0.column < $1.column }
            }
        }
    }

    /// Numbers, texts, FALSE, TRUE, errors, and at last nothing.
    private static func order(_ left: CellValue, _ right: CellValue, isDescending: Bool) -> Int {
        switch (left, right) {
        case (.empty, .empty): return 0
        case (.empty, _): return 1
        case (_, .empty): return -1
        default: break
        }
        let order: Int
        switch (left, right) {
        case (.error, .error): order = 0
        case (.error, _): order = 1
        case (_, .error): order = -1
        default: order = left.compared(to: right) ?? 0
        }
        return isDescending ? -order : order
    }
}

extension Cell {
    /// The same cell at another place, with what its formula names moved along.
    func copied(rows: Int, columns: Int, in sheet: String) -> Cell {
        var copy = self
        copy.column += columns
        if let formula {
            let text = FormulaText.changed(formula.text, in: sheet, by: .copied(rows: rows, columns: columns))
            copy.formula = CellFormula(text)
        }
        return copy
    }
}
