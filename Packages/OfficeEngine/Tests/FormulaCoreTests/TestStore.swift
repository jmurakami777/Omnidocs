@testable import FormulaCore

/// A small workbook in memory.
final class TestStore: CellStore {
    var sheets: [String]
    var cells: [CellAddress: CellValue] = [:]
    var formulas: [CellAddress: String] = [:]
    var names: [String: String] = [:]
    var tables: [String: CellArea] = [:]
    var hiddenRows: Set<Int> = []
    let calculator = SheetCalculator()

    init(_ sheets: [String] = ["One", "Two"]) { self.sheets = sheets }

    subscript(_ name: String, sheet: Int = 0) -> CellValue {
        CellPosition(name).map { value(sheet, $0) } ?? .empty
    }

    /// Writes a value, or a formula that begins with "=", and calculates.
    @discardableResult
    func write(_ entries: [String: CellValue], sheet: Int = 0, now: Double = 46_000.5) -> SheetCalculator.Outcome {
        var changed: [CellAddress] = []
        for (name, value) in entries {
            guard let cell = CellPosition(name) else { continue }
            let address = CellAddress(sheet: sheet, cell: cell)
            changed.append(address)
            if case .text(let text) = value, text.hasPrefix("=") {
                formulas[address] = String(text.dropFirst())
                calculator.set(formulas[address], at: address, in: self)
            } else {
                formulas[address] = nil
                calculator.set(nil, at: address, in: self)
                setResult(value, sheet, cell)
            }
        }
        return calculator.calculate(after: changed, in: self, now: now)
    }

    func calculateAll() {
        for (address, text) in formulas { calculator.set(text, at: address, in: self) }
        _ = calculator.calculate(after: formulas.keys, in: self, now: 46_000.5)
    }

    /// The value that a formula would have in this cell.
    func result(of text: String, at cell: CellPosition) -> CellValue {
        guard let formula = try? FormulaParser.formula(text) else { return .error(.name) }
        let context = CalculationContext(source: self, sheet: 0, cell: cell, now: 46_000.5, cache: LookupCache())
        return Calculator(context).result(of: formula)
    }

    // MARK: CellStore

    func sheet(named name: String) -> Int? { sheets.firstIndex { $0.isSheet(name) } }
    func value(_ sheet: Int, _ cell: CellPosition) -> CellValue {
        cells[CellAddress(sheet: sheet, cell: cell)] ?? .empty
    }

    func setResult(_ value: CellValue, _ sheet: Int, _ cell: CellPosition) {
        cells[CellAddress(sheet: sheet, cell: cell)] = value == .empty ? nil : value
    }

    func forEach(_ sheet: Int, in range: CellRange, _ body: (CellPosition, CellValue) throws -> Void) rethrows {
        let found = cells.filter { $0.key.sheet == sheet && range.contains($0.key.cell) }
        for (address, value) in found.sorted(by: { $0.key.cell < $1.key.cell }) { try body(address.cell, value) }
    }

    func extent(_ sheet: Int) -> (rows: Int, columns: Int) {
        let used = cells.keys.filter { $0.sheet == sheet }.map(\.cell)
        return ((used.map(\.row).max() ?? -1) + 1, (used.map(\.column).max() ?? -1) + 1)
    }

    func isFormula(_ sheet: Int, _ cell: CellPosition) -> Bool {
        formulas[CellAddress(sheet: sheet, cell: cell)] != nil
    }

    func isSubtotal(_ sheet: Int, _ cell: CellPosition) -> Bool {
        formulas[CellAddress(sheet: sheet, cell: cell)]?.hasPrefix("SUBTOTAL(") == true
    }

    func isHidden(_ sheet: Int, row: Int, byFilterOnly: Bool) -> Bool { hiddenRows.contains(row) }
    func definition(_ name: String, sheet: Int) -> Formula? {
        names[name.lowercased()].flatMap { try? FormulaParser.formula($0) }
    }
    func table(_ name: String, part: String, sheet: Int, row: Int) -> CellArea? { tables[name + part] }
}
