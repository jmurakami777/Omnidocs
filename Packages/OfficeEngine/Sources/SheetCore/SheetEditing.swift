import Foundation
import FormulaCore
import OOXMLCore

/// Changes of cells. Everything that a formula needs is calculated by the engine afterwards.
extension Workbook {
    /// More at once would take too long, and is hardly meant.
    static let mostCellsAtOnce = 1_000_000
    private static let longestText = 32_767

    mutating func change(_ id: Int, _ body: (inout Sheet) throws -> Void) throws {
        guard let index = index(of: id) else { return }
        try body(&sheets[index])
    }

    /// Everything that can be in the way when the content of cells changes.
    func demandFree(_ ranges: [CellRange], in sheet: Sheet) throws(SheetProblem) {
        for range in ranges {
            for array in sheet.arrays where array.overlap(range) != nil && !range.contains(array) { throw .partOfArray }
            for pivot in sheet.pivots where pivot.overlap(range) != nil { throw .pivotInTheWay }
        }
        guard sheet.isProtected else { return }
        for range in ranges {
            let isSmall = range.count <= 10_000
            let cells = isSmall ? range.rows.flatMap { row in
                range.columns.map { CellPosition(row: row, column: $0) }
            } : []
            guard isSmall, cells.allSatisfy({ !styles[look: sheet.look(at: $0)].isLocked }) else { throw .protected }
        }
    }

    // MARK: Typing

    /// - Parameter text: as somebody has typed it.
    public mutating func type(_ text: String, into cell: CellPosition, of id: Int) throws {
        guard let index = index(of: id) else { return }
        let sheet = sheets[index]
        let cell = sheet.merges.first { $0.contains(cell) }?.start ?? cell
        try demandFree([CellRange(cell)], in: sheet)
        var look = sheet.look(at: cell)
        let format = styles[look: look].format
        let (value, formula, newFormat) = try Self.content(of: text, format: format, date1904: date1904)
        if let newFormat, format.isGeneral { look = styles.look(look, changedBy: .format(newFormat)) }
        if case .text(let text) = value, text.contains("\n") { look = styles.look(look, changedBy: .wraps(true)) }
        sheets[index].grid.change(cell) { found in
            found = Cell(column: cell.column, look: look, value: value, formula: formula)
        }
        sheets[index].arrays.removeAll { $0 == CellRange(cell) }
    }

    /// Finds out at once whether a text can be typed, without changing anything.
    public func check(_ text: String, for cell: CellPosition, of id: Int) throws(SheetProblem) {
        guard let sheet = sheet(id) else { return }
        let cell = sheet.merges.first { $0.contains(cell) }?.start ?? cell
        try demandFree([CellRange(cell)], in: sheet)
        _ = try Self.content(of: text, format: styles[look: sheet.look(at: cell)].format, date1904: date1904)
    }

    /// What a typed text means in a cell with this format.
    static func content(
        of text: String, format: NumberFormat, date1904: Bool
    ) throws(SheetProblem) -> (value: CellValue, formula: CellFormula?, format: String?) {
        if text.isEmpty { return (.empty, nil, nil) }
        let cut = TableWriter.shortened(text)
        if format.isText { return (.text(cut), nil, nil) }
        if text.hasPrefix("="), text.count > 1 { return (.empty, try formula(String(text.dropFirst())), nil) }
        // The way of Excel to say that something is a text.
        if text.hasPrefix("'") { return (.text(String(cut.dropFirst())), nil, nil) }
        let plain = text.trimmingCharacters(in: .whitespaces)
        if ["true", "false"].contains(plain.lowercased()) { return (.bool(plain.lowercased() == "true"), nil, nil) }
        if let error = CellError(rawValue: plain.uppercased()) { return (.error(error), nil, nil) }
        guard let reading = NumberText.read(plain) else { return (.text(cut), nil, nil) }
        var number = reading.number
        let isDate = reading.format.map { NumberFormat($0).isTime } == true
        if isDate, date1904, number >= Double(DateParts.shift1904) { number -= Double(DateParts.shift1904) }
        // Somebody who types 5 into a cell with percent means 5%.
        if reading.format == nil, format.code.contains("%"), abs(number) >= 1 { number /= 100 }
        return (.number(number), nil, reading.format)
    }

    private static func formula(_ typed: String) throws(SheetProblem) -> CellFormula {
        let text = FormulaText.stored(typed)
        do throws(FormulaProblem) {
            _ = try FormulaParser.formula(text)
        } catch {
            if error == .notUnderstood { throw .formula }
        }
        // Their names need marks that this app does not write.
        for name in ["LET", "LAMBDA"] where text.contains("_xlfn." + name + "(") { throw .function(name) }
        guard text.utf16.count <= 8_192 else { throw .formula }
        return CellFormula(text)
    }

    /// What somebody sees when changing the cell. Typed again, it means the same.
    public func typed(_ cell: CellPosition, of id: Int) -> String {
        guard let sheet = sheet(id), let found = sheet.grid[cell] else { return "" }
        if let formula = found.formula { return "=" + FormulaText.shown(formula.text) }
        let format = styles[look: found.look].format
        switch found.value {
        case .number(let number):
            if format.isTime { return Self.typedDate(number, date1904: date1904) ?? NumberText.general(number) }
            if format.code.contains("%"), let text = Self.typedPercent(number) { return text }
            return NumberText.general(number)
        case .text(let text):
            let isPlain = (try? Self.content(of: text, format: format, date1904: date1904))?.value == .text(text)
            return isPlain ? text : "'" + text
        default: return found.value.text
        }
    }

    private static func typedPercent(_ number: Double) -> String? {
        let text = NumberText.general(number * 100) + "%"
        return NumberText.read(text)?.number == number ? text : nil
    }

    private static func typedDate(_ number: Double, date1904: Bool) -> String? {
        let serial = number + (date1904 ? Double(DateParts.shift1904) : 0)
        let code = serial < 1 ? "hh:mm:ss" : serial == serial.rounded() ? "dd.mm.yyyy" : "dd.mm.yyyy hh:mm:ss"
        guard let text = NumberFormat(code).text(.number(serial)), let read = NumberText.read(text) else { return nil }
        return abs(read.number - serial) < 1e-9 ? text : nil
    }

    // MARK: Areas

    public enum Clearing: Sendable { case content, look, all }

    public mutating func clear(_ clearing: Clearing, in ranges: [CellRange], of id: Int) throws {
        guard let index = index(of: id) else { return }
        if clearing != .look { try demandFree(ranges, in: sheets[index]) }
        if clearing != .content { try change(look: .plain, in: ranges, of: id) }
        guard clearing != .look else { return }
        for range in ranges {
            var cells: [CellPosition] = []
            sheets[index].grid.forEachCell(in: range) { position, cell in if !cell.isBlank { cells.append(position) } }
            for position in cells {
                sheets[index].grid.change(position) { $0 = Cell(column: position.column, look: $0.look) }
            }
            sheets[index].arrays.removeAll { range.contains($0) }
        }
    }

    public mutating func change(look change: LookChange, in ranges: [CellRange], of id: Int) throws {
        try self.change(looksIn: ranges, of: id) { _, _ in change }
    }

    /// - Parameter change: the change for a cell of the area. Nil: it stays as it is.
    mutating func change(
        looksIn ranges: [CellRange], of id: Int, _ change: (CellPosition, CellRange) -> LookChange?
    ) throws {
        guard let index = index(of: id) else { return }
        guard !sheets[index].isProtected else { throw SheetProblem.protected }
        for range in ranges {
            if range.isWholeColumns || range.isWholeRows {
                changeWhole(range, sheet: index) { change($0, range) }
                continue
            }
            guard range.count <= Self.mostCellsAtOnce else { throw SheetProblem.tooManyCells }
            for row in range.rows {
                try Task.checkCancellation()
                for column in range.columns {
                    let cell = CellPosition(row: row, column: column)
                    if let change = change(cell, range) { self.change(cell, sheet: index, change) }
                }
            }
        }
    }

    private mutating func change(_ cell: CellPosition, sheet index: Int, _ change: LookChange) {
        let old = sheets[index].look(at: cell), new = styles.look(old, changedBy: change)
        guard new != old || sheets[index].grid[cell] != nil else { return }
        if new != old { sheets[index].grid.change(cell) { $0.look = new } }
    }

    /// Rows and columns have a look of their own for cells that are not there.
    private mutating func changeWhole(_ range: CellRange, sheet index: Int, _ change: (CellPosition) -> LookChange?) {
        var cells: [CellPosition] = []
        sheets[index].grid.forEachCell(in: range) { position, _ in cells.append(position) }
        if range.isWholeColumns {
            // Where a row has a look, that would win.
            sheets[index].grid.forEachRow { number, row in
                guard row[attribute: "customFormat"] == "1" else { return }
                for column in range.columns.prefix(CellPosition.columns) where row[column] == nil {
                    if range.columns.count < 1_000 { cells.append(CellPosition(row: number, column: column)) }
                }
            }
        }
        for cell in cells { if let change = change(cell) { self.change(cell, sheet: index, change) } }
        guard let whole = change(range.start) else { return }
        var styles = styles
        if range.isWholeColumns {
            sheets[index].changeColumns(range.columns) { column in
                let old = column.whole("style") ?? 0, new = styles.look(old, changedBy: whole)
                column["style"] = new == 0 ? nil : "\(new)"
            }
        }
        if range.isWholeRows, range.rows.count <= 10_000 || range.isWholeColumns {
            var rows = range.rows
            if range.isWholeColumns { rows = 0...max(0, sheets[index].grid.extent.rows - 1) }
            for number in rows {
                let hasLook = sheets[index].grid[row: number]?[attribute: "customFormat"] == "1"
                if range.isWholeColumns, !hasLook { continue }
                sheets[index].grid.changeRow(number) { row in
                    let old = row[attribute: "s"].flatMap { FileNumber.whole($0) } ?? 0
                    let new = styles.look(old, changedBy: whole)
                    row[attribute: "s"] = "\(new)"
                    row[attribute: "customFormat"] = "1"
                }
            }
        }
        self.styles = styles
    }

    // MARK: Lines

    public enum LinePlace: CaseIterable, Sendable { case all, none, outline, top, bottom, left, right }

    public mutating func setLines(
        _ place: LinePlace, _ line: CellLook.Line = CellLook.Line(.thin), in ranges: [CellRange], of id: Int
    ) throws {
        try change(looksIn: ranges, of: id) { cell, range in
            var lines: [CellLook.Edge: CellLook.Line?] = [:]
            let outer: [CellLook.Edge: Bool] = [
                .top: cell.row == range.rows.lowerBound, .bottom: cell.row == range.rows.upperBound,
                .left: cell.column == range.columns.lowerBound, .right: cell.column == range.columns.upperBound,
            ]
            for edge in CellLook.Edge.allCases {
                let isOuter = outer[edge] == true
                switch place {
                case .all: lines[edge] = .some(line)
                case .none: lines[edge] = .some(nil)
                case .outline: if isOuter { lines[edge] = .some(line) }
                case .top: if isOuter, edge == .top { lines[edge] = .some(line) }
                case .bottom: if isOuter, edge == .bottom { lines[edge] = .some(line) }
                case .left: if isOuter, edge == .left { lines[edge] = .some(line) }
                case .right: if isOuter, edge == .right { lines[edge] = .some(line) }
                }
            }
            return lines.isEmpty ? nil : .lines(lines)
        }
        // The neighbor can have drawn the same line.
        if place == .none { try removeLinesAround(ranges, of: id) }
    }

    private mutating func removeLinesAround(_ ranges: [CellRange], of id: Int) throws {
        let before = self
        for range in ranges where !range.isWholeRows && !range.isWholeColumns {
            let (rows, columns) = (range.rows, range.columns)
            var sides: [(CellRange, CellLook.Edge)] = []
            if rows.lowerBound > 0 {
                sides.append((CellRange(rows: rows.lowerBound - 1...rows.lowerBound - 1, columns: columns), .bottom))
            }
            if columns.lowerBound > 0 {
                sides.append((CellRange(rows: rows, columns: columns.lowerBound - 1...columns.lowerBound - 1), .right))
            }
            if rows.upperBound + 1 < CellPosition.rows {
                sides.append((CellRange(rows: rows.upperBound + 1...rows.upperBound + 1, columns: columns), .top))
            }
            if columns.upperBound + 1 < CellPosition.columns {
                sides.append((CellRange(rows: rows, columns: columns.upperBound + 1...columns.upperBound + 1), .left))
            }
            for (side, edge) in sides {
                try change(looksIn: [side], of: id) { cell, _ in
                    before.hasLine(cell, edge, id) ? .lines([edge: nil]) : nil
                }
            }
        }
    }

    private func hasLine(_ cell: CellPosition, _ edge: CellLook.Edge, _ id: Int) -> Bool {
        guard let look = sheet(id)?.grid[cell]?.look else { return false }
        return styles[look: look].lines[edge] != nil
    }

    // MARK: Merging

    /// Only the content of the first cell stays.
    public mutating func merge(_ range: CellRange, of id: Int) throws {
        guard let index = index(of: id), range.count > 1 else { return }
        guard !sheets[index].isProtected else { throw SheetProblem.protected }
        guard !sheets[index].tables.contains(where: { $0.range.overlap(range) != nil }) else {
            throw SheetProblem.tableInTheWay
        }
        let others = sheets[index].merges.filter { $0.overlap(range) != nil }
        let whole = others.reduce(range) { $0.union($1) }
        try demandFree([whole], in: sheets[index])
        var filled: [CellPosition] = []
        sheets[index].grid.forEachCell(in: whole) { position, cell in if !cell.isBlank { filled.append(position) } }
        if let first = filled.first, first != whole.start, let cell = sheets[index].grid[first] {
            let moved = Cell(column: whole.start.column, look: cell.look, value: cell.value)
            sheets[index].grid.change(whole.start) { $0 = moved }
        }
        for position in filled where position != whole.start {
            sheets[index].grid.change(position) { $0 = Cell(column: position.column, look: $0.look) }
        }
        sheets[index].merges = sheets[index].merges.filter { $0.overlap(whole) == nil } + [whole]
    }

    public mutating func separate(_ ranges: [CellRange], of id: Int) throws {
        try change(id) { sheet in
            guard !sheet.isProtected else { throw SheetProblem.protected }
            sheet.merges.removeAll { merged in ranges.contains { $0.overlap(merged) != nil } }
        }
    }

    // MARK: Sizes

    public mutating func setWidth(_ width: Double, ofColumns columns: ClosedRange<Int>, of id: Int) throws {
        try change(id) { $0.setWidth(width, ofColumns: columns) }
    }

    public mutating func setHeight(
        _ height: Double, ofRows rows: ClosedRange<Int>, isFixed: Bool = true, of id: Int
    ) throws {
        try change(id) { $0.setHeight(height, ofRows: rows, isFixed: isFixed) }
    }

    public mutating func show(rows: ClosedRange<Int>? = nil, columns: ClosedRange<Int>? = nil, of id: Int) throws {
        try change(id) { sheet in
            if let rows { sheet.showRows(rows) }
            if let columns { sheet.showColumns(columns) }
        }
    }

    public mutating func freeze(rows: Int, columns: Int, of id: Int) throws {
        try change(id) { $0.frozen = (rows, columns) }
    }
}
