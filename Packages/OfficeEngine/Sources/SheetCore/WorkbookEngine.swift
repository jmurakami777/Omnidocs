import Foundation
import FormulaCore

/// Holds a workbook, calculates it after each change, and goes back when somebody wants to.
public actor WorkbookEngine {
    /// What the screen shows. A copy costs nothing until one of them changes.
    public struct State: Sendable {
        public fileprivate(set) var book: Workbook
        /// They keep an old value, because the app cannot calculate them.
        public fileprivate(set) var stale: Set<CellAddress> = []
        /// They depend on themselves.
        public fileprivate(set) var circular: Set<CellAddress> = []
        public fileprivate(set) var undoTitle: String?
        public fileprivate(set) var redoTitle: String?
        /// Goes up with each change.
        public fileprivate(set) var version = 0
    }

    private struct Step {
        let title: String
        let book: Workbook
        let stale: Set<CellAddress>
        let circular: Set<CellAddress>
    }

    private static let mostSteps = 100

    private let store: WorkbookStore
    private var calculator = SheetCalculator()
    private var past: [Step] = []
    private var future: [Step] = []
    private var stale: Set<CellAddress> = []
    private var circular: Set<CellAddress> = []
    private var version = 0
    private let zone: TimeZone

    /// Values in the file are right. Only what is missing, and what depends on today, is calculated.
    public init(_ book: Workbook, zone: TimeZone = .current) {
        store = WorkbookStore(book)
        self.zone = zone
        let missing = Self.addFormulas(to: calculator, of: store)
        let outcome = calculator.calculate(
            after: missing, in: store, now: DateParts.serial(Date.now, in: zone), date1904: book.date1904
        )
        circular = outcome.circular
        // Unknown functions without a value: there is nothing to show.
        for address in outcome.stale where store.value(address.sheet, address.cell).isEmpty {
            store.setResult(.error(.name), address.sheet, address.cell)
        }
    }

    /// - Returns: the formulas without a value.
    private static func addFormulas(to calculator: SheetCalculator, of store: WorkbookStore) -> [CellAddress] {
        var missing: [CellAddress] = []
        for sheet in store.book.sheets {
            sheet.grid.forEachRow { number, row in
                for cell in row.cells {
                    guard let formula = cell.formula else { continue }
                    let address = CellAddress(sheet: sheet.id, cell: CellPosition(row: number, column: cell.column))
                    set(formula, at: address, in: calculator, store)
                    if cell.value.isEmpty { missing.append(address) }
                }
            }
        }
        return missing
    }

    private static func set(
        _ formula: CellFormula?, at address: CellAddress, in calculator: SheetCalculator, _ store: WorkbookStore
    ) {
        let isArray = formula?.array != nil || formula?.isDataTable == true
        calculator.set(formula?.text, at: address, isArray: isArray, in: store)
    }

    public var state: State {
        State(
            book: store.book, stale: stale, circular: circular, undoTitle: past.last?.title,
            redoTitle: future.last?.title, version: version
        )
    }

    /// Why the app cannot calculate a formula.
    public func problem(at address: CellAddress) -> FormulaProblem? { calculator.problem(at: address) }

    // MARK: Changing

    /// - Parameters:
    ///   - title: for the button that takes the change back.
    ///   - edit: when it throws, nothing changes.
    @discardableResult
    public func change<Answer: Sendable>(
        _ title: String, _ edit: @Sendable (inout Workbook) throws -> Answer
    ) throws -> (state: State, answer: Answer) {
        let before = Step(title: title, book: store.book, stale: stale, circular: circular)
        var book = store.book
        let answer = try edit(&book)
        past.append(before)
        if past.count > Self.mostSteps { past.removeFirst() }
        future = []
        apply(book, calculates: true)
        return (state, answer)
    }

    public func undo() -> State {
        guard let step = past.popLast() else { return state }
        future.append(Step(title: step.title, book: store.book, stale: stale, circular: circular))
        restore(step)
        return state
    }

    public func redo() -> State {
        guard let step = future.popLast() else { return state }
        past.append(Step(title: step.title, book: store.book, stale: stale, circular: circular))
        restore(step)
        return state
    }

    /// Today and now, when the app comes back or somebody asks for it.
    public func calculateAgain() -> State {
        calculate(after: [], hidesOtherRows: false)
        return state
    }

    private func restore(_ step: Step) {
        apply(step.book, calculates: false)
        (stale, circular) = (step.stale, step.circular)
    }

    private func apply(_ book: Workbook, calculates: Bool) {
        version += 1
        let old = store.book
        store.replace(with: book)
        guard old.hasSameNames(as: book) else {
            // Any formula can mean something else now.
            calculator = SheetCalculator()
            let missing = Self.addFormulas(to: calculator, of: store)
            guard calculates else { return }
            let changed = Set(missing).union(differences(from: old, to: book).cells)
            calculate(after: Array(changed), hidesOtherRows: true)
            return
        }
        let (cells, hidesOtherRows) = differences(from: old, to: book)
        for address in cells {
            let formula = book.sheet(address.sheet)?.grid[address.cell]?.formula
            if formula == nil, old.sheet(address.sheet)?.grid[address.cell]?.formula == nil { continue }
            Self.set(formula, at: address, in: calculator, store)
        }
        if calculates { calculate(after: cells, hidesOtherRows: hidesOtherRows) }
    }

    private func differences(from old: Workbook, to new: Workbook) -> (cells: [CellAddress], hidesOtherRows: Bool) {
        var cells: [CellAddress] = [], hidesOtherRows = false
        let ids = Set(old.sheets.map(\.id) + new.sheets.map(\.id))
        for id in ids {
            let one = old.sheet(id), two = new.sheet(id)
            if let one, let two, one.cellStamp == two.cellStamp { continue }
            let (changed, rows) = (one?.grid ?? CellGrid()).differences(to: two?.grid ?? CellGrid())
            cells += changed.map { CellAddress(sheet: id, cell: $0) }
            hidesOtherRows = hidesOtherRows || rows
        }
        return (cells, hidesOtherRows)
    }

    private func calculate(after cells: [CellAddress], hidesOtherRows: Bool) {
        let outcome = calculator.calculate(
            after: cells, hidesOtherRows: hidesOtherRows, in: store, now: DateParts.serial(Date.now, in: zone),
            date1904: store.book.date1904
        )
        for address in outcome.stale where store.value(address.sheet, address.cell).isEmpty {
            store.setResult(.error(.name), address.sheet, address.cell)
        }
        func isFormula(_ address: CellAddress) -> Bool { store.isFormula(address.sheet, address.cell) }
        stale = stale.union(outcome.stale).filter(isFormula)
        circular = circular.subtracting(outcome.changed).union(outcome.circular).filter(isFormula)
        for address in outcome.circular where store.value(address.sheet, address.cell).isEmpty {
            store.setResult(.number(0), address.sheet, address.cell)
        }
        version += 1
    }

    // MARK: Saving

    /// - Parameter file: must not exist yet.
    public func write(to file: URL) throws { try store.book.write(to: file, isStale: !stale.isEmpty) }
}

extension Workbook {
    /// Whether every name in a formula still means the same.
    fileprivate func hasSameNames(as other: Workbook) -> Bool {
        names == other.names && sheets.count == other.sheets.count && zip(sheets, other.sheets).allSatisfy {
            $0.id == $1.id && $0.name == $1.name && $0.tables == $1.tables
        }
    }
}
