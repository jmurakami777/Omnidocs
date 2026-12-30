import FormulaCore

/// Cells that somebody has copied or cut.
public struct SheetClip: Sendable {
    public let sheet: Int
    public let range: CellRange
    public let isCut: Bool
    let sheetName: String
    let cells: [CellPosition: Cell]
    let merges: [CellRange]
    /// For other apps: columns with tabs between them.
    public let text: String
}

public enum Pasting: Sendable { case all, values, looks }

extension Workbook {
    /// - Parameter range: is cut down to the cells that are in use.
    public func clip(_ range: CellRange, of id: Int, isCut: Bool = false) throws(SheetProblem) -> SheetClip? {
        guard let sheet = sheet(id) else { return nil }
        if isCut { try demandFree([range], in: sheet) }
        let extent = sheet.grid.extent
        var used = range
        if range.isWholeColumns { used.rows = 0...max(0, extent.rows - 1) }
        if range.isWholeRows { used.columns = 0...max(0, extent.columns - 1) }
        guard used.count <= Self.mostCellsAtOnce else { throw .tooManyCells }
        var cells: [CellPosition: Cell] = [:], lines: [String] = []
        for number in used.rows where !sheet.isHidden(row: number) || isCut {
            let row = sheet.grid[row: number]
            var texts: [String] = []
            for column in used.columns {
                guard let cell = row?[column] else {
                    texts.append("")
                    continue
                }
                cells[CellPosition(row: number, column: column)] = cell
                texts.append(Self.field(shown(cell)))
            }
            lines.append(texts.joined(separator: "\t"))
        }
        return SheetClip(
            sheet: id, range: used, isCut: isCut, sheetName: sheet.name, cells: cells,
            merges: sheet.merges.filter(used.contains), text: lines.joined(separator: "\n")
        )
    }

    private static func field(_ text: String) -> String {
        guard text.contains(where: { $0.isNewline || $0 == "\t" }) else { return text }
        return "\"" + text.replacing("\"", with: "\"\"") + "\""
    }

    /// - Parameter target: when it is larger than what was copied, that is repeated.
    /// - Returns: the cells that are new.
    @discardableResult
    public mutating func paste(
        _ clip: SheetClip, _ what: Pasting = .all, at target: CellRange, of id: Int
    ) throws -> CellRange? {
        guard let index = index(of: id) else { return nil }
        let size = clip.range
        func times(_ wanted: Int, _ one: Int) -> Int { !clip.isCut && wanted % one == 0 ? wanted / one : 1 }
        let down = target.isWholeColumns ? 1 : times(target.rows.count, size.rows.count)
        let right = target.isWholeRows ? 1 : times(target.columns.count, size.columns.count)
        let last = CellPosition(
            row: target.start.row + down * size.rows.count - 1,
            column: target.start.column + right * size.columns.count - 1
        )
        guard last.row < CellPosition.rows, last.column < CellPosition.columns else { throw SheetProblem.noRoom }
        let area = CellRange(target.start, last)
        guard area.count <= Self.mostCellsAtOnce else { throw SheetProblem.tooManyCells }
        try demandFree([area], in: sheets[index])
        if what != .values, sheets[index].isProtected { throw SheetProblem.protected }
        if clip.isCut {
            try move(clip, to: area, sheet: index)
            return area
        }
        if what == .all { sheets[index].merges.removeAll { $0.overlap(area) != nil } }
        for row in 0..<down {
            for column in 0..<right {
                let start = CellPosition(
                    row: area.start.row + row * size.rows.count,
                    column: area.start.column + column * size.columns.count
                )
                try put(clip, what, at: start, sheet: index)
            }
        }
        return area
    }

    private mutating func put(_ clip: SheetClip, _ what: Pasting, at start: CellPosition, sheet index: Int) throws {
        let rows = start.row - clip.range.start.row, columns = start.column - clip.range.start.column
        for row in clip.range.rows {
            try Task.checkCancellation()
            for column in clip.range.columns {
                let source = clip.cells[CellPosition(row: row, column: column)]
                let target = CellPosition(row: row + rows, column: column + columns)
                put(source, what, at: target, moved: (rows, columns), from: clip.sheetName, sheet: index)
            }
        }
        guard what == .all else { return }
        sheets[index].merges += clip.merges.map { merged in
            CellRange(
                CellPosition(row: merged.start.row + rows, column: merged.start.column + columns),
                CellPosition(row: merged.end.row + rows, column: merged.end.column + columns)
            )
        }
    }

    private mutating func put(
        _ source: Cell?, _ what: Pasting, at target: CellPosition, moved: (rows: Int, columns: Int),
        from sheet: String, sheet index: Int
    ) {
        let look = sheets[index].look(at: target)
        if source == nil, sheets[index].grid[target] == nil { return }
        switch what {
        case .looks:
            sheets[index].grid.change(target) { $0.look = source?.look ?? 0 }
        case .values:
            let value = source?.value ?? .empty
            sheets[index].grid.change(target) { $0 = Cell(column: target.column, look: look, value: value) }
        case .all:
            let empty = Cell(column: target.column)
            var copy = source?.copied(rows: moved.rows, columns: moved.columns, in: sheet) ?? empty
            // Only one cell can have the answers of a formula for many.
            if source?.formula?.array != nil || source?.formula?.isDataTable == true { copy.formula = nil }
            copy.extras = nil
            let new = copy
            sheets[index].grid.change(target) { $0 = new }
        }
    }

    /// Everything that named the old place names the new one.
    private mutating func move(_ clip: SheetClip, to area: CellRange, sheet index: Int) throws {
        guard let source = self.index(of: clip.sheet) else { return }
        let old = sheets[source].name, new = sheets[index].name
        try moveNames(by: .moved(clip.range, sheet: old, to: area.start, inSheet: new))
        let rows = area.start.row - clip.range.start.row, columns = area.start.column - clip.range.start.column
        var moved: [CellPosition: Cell] = [:]
        for position in clip.cells.keys {
            guard var cell = sheets[source].grid[position] else { continue }
            if source != index, let formula = cell.formula {
                cell.formula = CellFormula(FormulaText.naming(old, in: formula.text), attributes: formula.attributes)
            }
            cell.column += columns
            moved[CellPosition(row: position.row + rows, column: position.column + columns)] = cell
            sheets[source].grid.change(position) { $0 = Cell(column: position.column) }
        }
        for row in area.rows {
            for column in area.columns {
                let target = CellPosition(row: row, column: column), cell = moved[target]
                if cell == nil, sheets[index].grid[target] == nil { continue }
                sheets[index].grid.change(target) { $0 = cell ?? Cell(column: column) }
            }
        }
        sheets[source].merges.removeAll { clip.range.contains($0) }
        sheets[index].merges.removeAll { $0.overlap(area) != nil }
        sheets[index].merges += clip.merges.map { merged in
            CellRange(
                CellPosition(row: merged.start.row + rows, column: merged.start.column + columns),
                CellPosition(row: merged.end.row + rows, column: merged.end.column + columns)
            )
        }
    }

    /// Rows and columns of texts from another app, as if somebody had typed them.
    @discardableResult
    public mutating func paste(texts: [[String]], at start: CellPosition, of id: Int) throws -> CellRange? {
        guard let index = index(of: id), let width = texts.map(\.count).max(), width > 0 else { return nil }
        let last = CellPosition(row: start.row + texts.count - 1, column: start.column + width - 1)
        guard last.row < CellPosition.rows, last.column < CellPosition.columns else { throw SheetProblem.noRoom }
        let area = CellRange(start, last)
        guard area.count <= Self.mostCellsAtOnce else { throw SheetProblem.tooManyCells }
        try demandFree([area], in: sheets[index])
        for (row, line) in texts.enumerated() {
            try Task.checkCancellation()
            for (column, text) in line.enumerated() {
                let cell = CellPosition(row: start.row + row, column: start.column + column)
                // A text that only looks like a formula is no reason to refuse all others.
                do {
                    try type(text, into: cell, of: id)
                } catch let problem as SheetProblem where text.hasPrefix("=") && problem != .protected {
                    try type("'" + text, into: cell, of: id)
                }
            }
        }
        return area
    }

    // MARK: Filling

    /// Repeats some cells until an area is full. Formulas go along.
    public mutating func copy(_ source: CellRange, to target: CellRange, of id: Int) throws {
        guard source != target, let clip = try clip(source, of: id) else { return }
        try paste(clip, at: target, of: id)
    }

    /// Goes on with the pattern of some cells into the cells next to them.
    /// - Parameter target: contains the source, and is larger in one direction.
    public mutating func fill(from source: CellRange, to target: CellRange, of id: Int) throws {
        guard let index = index(of: id), target.contains(source), target != source else { return }
        guard target.count <= Self.mostCellsAtOnce else { throw SheetProblem.tooManyCells }
        try demandFree([target], in: sheets[index])
        guard !sheets[index].merges.contains(where: { $0.overlap(target) != nil }) else {
            throw SheetProblem.mergedCells
        }
        let isDown = target.columns == source.columns, sheet = sheets[index]
        let lines = isDown ? source.columns : source.rows, known = isDown ? source.rows : source.columns
        let wanted = isDown ? target.rows : target.columns
        for line in lines {
            try Task.checkCancellation()
            func position(_ place: Int) -> CellPosition {
                isDown ? CellPosition(row: place, column: line) : CellPosition(row: line, column: place)
            }
            let cells = known.map { sheet.grid[position($0)] }
            let isDate = cells.first.flatMap { $0 }.map { styles[look: $0.look].format.isTime } ?? false
            let series = FillSeries(cells.map { $0?.formula == nil ? $0?.value : nil }, isDate: isDate)
            for place in wanted where !known.contains(place) {
                let distance = place - known.lowerBound, count = known.count
                let from = ((distance % count) + count) % count, target = position(place)
                let steps = place - known.lowerBound - from
                guard var cell = cells[from]?.copied(
                    rows: isDown ? steps : 0, columns: isDown ? 0 : steps, in: sheet.name
                ) else {
                    guard sheet.grid[target] != nil else { continue }
                    sheets[index].grid.change(target) { $0 = Cell(column: target.column) }
                    continue
                }
                if let value = series?.value(at: distance) {
                    cell.value = value
                    cell.sharedText = -1
                }
                if cell.formula != nil { cell.value = .empty }
                cell.extras = nil
                let new = cell
                sheets[index].grid.change(target) { $0 = new }
            }
        }
    }
}

/// Numbers that grow by the same step, or texts with a number at the end.
struct FillSeries {
    private enum Kind {
        case numbers(start: Double, step: Double)
        case texts([(start: String, number: Int, length: Int)])
    }

    private let kind: Kind

    /// Nil: the cells are only repeated.
    init?(_ values: [CellValue?], isDate: Bool) {
        let numbers = values.compactMap { value -> Double? in
            if case .number(let number)? = value { number } else { nil }
        }
        if numbers.count == values.count, numbers.count > 1 || isDate {
            let count = Double(numbers.count), middle = (count - 1) / 2
            guard count > 1 else {
                kind = .numbers(start: numbers[0], step: 1)
                return
            }
            // The straight line that comes closest to all of them.
            let mean = numbers.reduce(0, +) / count
            var above = 0.0, below = 0.0
            for (index, number) in numbers.enumerated() {
                let distance = Double(index) - middle
                above += distance * (number - mean)
                below += distance * distance
            }
            let step = above / below
            kind = .numbers(start: mean - step * middle, step: step)
            return
        }
        let texts = values.compactMap { value -> (start: String, number: Int, length: Int)? in
            guard case .text(let text)? = value else { return nil }
            let digits = String(text.reversed().prefix { ("0"..."9").contains($0) }.reversed())
            guard let number = Int(digits), digits.count < 10 else { return nil }
            return (String(text.dropLast(digits.count)), number, digits.count)
        }
        guard texts.count == values.count, !texts.isEmpty, texts.allSatisfy({ $0.start == texts[0].start }) else {
            return nil
        }
        kind = .texts(texts)
    }

    /// - Parameter place: 0 for the first cell that was there.
    func value(at place: Int) -> CellValue? {
        switch kind {
        case .numbers(let start, let step):
            let number = start + step * Double(place)
            // Without the last digits that only come from calculating.
            return .number((number * 1e10).rounded() / 1e10)
        case .texts(let texts):
            let step = texts.count > 1 ? texts[1].number - texts[0].number : 1
            let number = texts[0].number + step * place
            guard number >= 0 else { return nil }
            let digits = String(number), zeros = max(0, texts[0].length - digits.count)
            return .text(texts[0].start + String(repeating: "0", count: zeros) + digits)
        }
    }
}
