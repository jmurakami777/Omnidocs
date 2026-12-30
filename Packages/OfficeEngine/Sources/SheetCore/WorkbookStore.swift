import FormulaCore

/// The cells of a workbook, as the calculator sees them.
final class WorkbookStore: CellStore {
    private struct NameKey: Hashable {
        let name: String
        let sheet: Int?
    }

    private(set) var book: Workbook

    /// Where a sheet stands in the list, by its number.
    private var places: [Int: Int] = [:]
    private var ids: [String: Int] = [:]
    private var definitions: [NameKey: Formula] = [:]
    private var hiding: [Int: [CellRange]] = [:]

    init(_ book: Workbook) {
        self.book = book
        readNames()
    }

    func replace(with new: Workbook) {
        book = new
        readNames()
    }

    private func readNames() {
        places = [:]
        ids = [:]
        definitions = [:]
        hiding = [:]
        for (place, sheet) in book.sheets.enumerated() {
            places[sheet.id] = place
            ids[sheet.name.folded] = sheet.id
            hiding[sheet.id] = sheet.filteredAreas
        }
        for name in book.names {
            guard let formula = try? FormulaParser.formula(name.text) else { continue }
            definitions[NameKey(name: name.name.folded, sheet: name.sheet)] = formula
        }
    }

    // MARK: Cells

    func sheet(named name: String) -> Int? { ids[name.folded] }

    func value(_ sheet: Int, _ cell: CellPosition) -> CellValue {
        guard let place = places[sheet] else { return .empty }
        return book.sheets[place].grid[cell]?.value ?? .empty
    }

    func setResult(_ value: CellValue, _ sheet: Int, _ cell: CellPosition) {
        guard let place = places[sheet] else { return }
        book.sheets[place].grid.change(cell) { found in
            found.value = value
            found.sharedText = -1
        }
    }

    func forEach(_ sheet: Int, in range: CellRange, _ body: (CellPosition, CellValue) throws -> Void) rethrows {
        guard let place = places[sheet] else { return }
        try book.sheets[place].grid.forEachCell(in: range) { position, cell in
            if !cell.value.isEmpty { try body(position, cell.value) }
        }
    }

    func extent(_ sheet: Int) -> (rows: Int, columns: Int) {
        places[sheet].map { book.sheets[$0].grid.extent } ?? (0, 0)
    }

    func isFormula(_ sheet: Int, _ cell: CellPosition) -> Bool { formula(sheet, cell) != nil }

    func isSubtotal(_ sheet: Int, _ cell: CellPosition) -> Bool {
        formula(sheet, cell)?.text.uppercased().hasPrefix("SUBTOTAL(") == true
    }

    private func formula(_ sheet: Int, _ cell: CellPosition) -> CellFormula? {
        places[sheet].flatMap { book.sheets[$0].grid[cell]?.formula }
    }

    func isHidden(_ sheet: Int, row: Int, byFilterOnly: Bool) -> Bool {
        guard let place = places[sheet], book.sheets[place].isHidden(row: row) else { return false }
        return !byFilterOnly || hiding[sheet]?.contains { $0.rows.contains(row) } == true
    }

    // MARK: Names

    func definition(_ name: String, sheet: Int) -> Formula? {
        definitions[NameKey(name: name.folded, sheet: sheet)] ?? definitions[NameKey(name: name.folded, sheet: nil)]
    }

    func table(_ name: String, part: String, sheet: Int, row: Int) -> CellArea? {
        for owner in book.sheets {
            guard let table = owner.tables.first(where: { $0.name.isSheet(name) }) else { continue }
            return table.area(part, row: row).map { CellArea(sheet: owner.id, range: $0) }
        }
        return nil
    }
}
