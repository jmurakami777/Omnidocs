public struct CellAddress: Hashable, Sendable {
    public let sheet: Int
    public let cell: CellPosition

    public init(sheet: Int, cell: CellPosition) {
        self.sheet = sheet
        self.cell = cell
    }
}

/// The cells of a workbook, which also take the results.
public protocol CellStore: CellSource, AnyObject {
    func setResult(_ value: CellValue, _ sheet: Int, _ cell: CellPosition)
}

/// Knows all formulas of a workbook, and calculates those again that a change concerns.
///
/// It belongs to one actor together with its store.
public final class SheetCalculator {
    /// What a calculation has done.
    public struct Outcome: Equatable, Sendable {
        /// Every cell with another value than before.
        public var changed: Set<CellAddress> = []
        /// They depend on themselves, and keep the value they had.
        public var circular: Set<CellAddress> = []
        /// This app cannot calculate them, and something they need has changed.
        public var stale: Set<CellAddress> = []
    }

    private struct Entry {
        let address: CellAddress
        /// Nil: the cell keeps its value.
        let formula: Formula?
        let problem: FormulaProblem?
        let inputs: FormulaInputs?

        var areas: [CellArea] { inputs?.areas ?? [] }
    }

    private var entries: [Entry?] = []
    private var free: [Int32] = []
    private var places: [CellAddress: Int32] = [:]
    private var index = InputIndex()
    private var volatile: Set<Int32> = []
    private var usersOfHiddenRows: Set<Int32> = []

    public init() {}

    public var count: Int { places.count }

    /// - Parameter text: without the "=". Nil: the cell has no formula any more.
    /// - Returns: why the app cannot calculate the formula.
    @discardableResult
    public func set(
        _ text: String?, at address: CellAddress, isArray: Bool = false, in store: any CellStore
    ) -> FormulaProblem? {
        remove(address)
        guard let text else { return nil }
        let entry = Self.entry(text, address, isArray, store)
        let place = free.popLast() ?? Int32(entries.count)
        if Int(place) < entries.count { entries[Int(place)] = entry } else { entries.append(entry) }
        places[address] = place
        index.add(place, entry.areas)
        if entry.inputs?.isVolatile == true { volatile.insert(place) }
        if entry.inputs?.needsHiddenRows == true { usersOfHiddenRows.insert(place) }
        return entry.problem
    }

    public func problem(at address: CellAddress) -> FormulaProblem? {
        places[address].flatMap { entries[Int($0)]?.problem }
    }

    /// Everything a formula needs, for colored frames while somebody changes it.
    public func areas(of address: CellAddress) -> [CellArea] {
        places[address].flatMap { entries[Int($0)]?.areas } ?? []
    }

    private static func entry(
        _ text: String, _ address: CellAddress, _ isArray: Bool, _ store: any CellStore
    ) -> Entry {
        do throws(FormulaProblem) {
            let formula = try FormulaParser.formula(text)
            let inputs = FormulaInputs(formula, sheet: address.sheet, cell: address.cell, store)
            let problem: FormulaProblem? = isArray ? .array : inputs.unknown.map { .function($0) }
            return Entry(
                address: address, formula: problem == nil ? formula : nil, problem: problem, inputs: inputs
            )
        } catch {
            return Entry(address: address, formula: nil, problem: error, inputs: nil)
        }
    }

    private func remove(_ address: CellAddress) {
        guard let place = places.removeValue(forKey: address), let entry = entries[Int(place)] else { return }
        index.remove(place, entry.areas)
        volatile.remove(place)
        usersOfHiddenRows.remove(place)
        entries[Int(place)] = nil
        free.append(place)
    }

    // MARK: Calculation

    /// - Parameters:
    ///   - cells: whose values or formulas have changed.
    ///   - now: the number of this moment, for TODAY and NOW.
    public func calculate(
        after cells: some Sequence<CellAddress>, hidesOtherRows: Bool = false, in store: any CellStore, now: Double,
        date1904: Bool = false
    ) -> Outcome {
        var concerned = Concerned(count: entries.count)
        for address in cells {
            if let place = places[address] { concerned.add(place) }
            forEachUser(of: address, &concerned) { $0.add($1) }
        }
        for place in volatile { concerned.add(place) }
        if hidesOtherRows { for place in usersOfHiddenRows { concerned.add(place) } }
        // Everything behind them, and how many of its inputs each one has to wait for.
        var next = 0
        while next < concerned.places.count {
            let entry = entries[Int(concerned.places[next])]
            next += 1
            guard let entry else { continue }
            forEachUser(of: entry.address, &concerned) { concerned, user in
                concerned.add(user)
                concerned.open[Int(user)] += 1
            }
        }
        return calculate(concerned, store, LookupCache(), now, date1904)
    }

    private func calculate(
        _ all: Concerned, _ store: any CellStore, _ cache: LookupCache, _ now: Double, _ date1904: Bool
    ) -> Outcome {
        var concerned = all, outcome = Outcome(), next = 0
        var ready = concerned.places.filter { concerned.open[Int($0)] == 0 }
        while next < ready.count {
            let place = ready[next]
            next += 1
            guard let entry = entries[Int(place)] else { continue }
            let address = entry.address
            if let formula = entry.formula {
                let context = CalculationContext(
                    source: store, sheet: address.sheet, cell: address.cell, now: now, cache: cache, date1904: date1904
                )
                let value = Calculator(context).result(of: formula)
                if value != store.value(address.sheet, address.cell) {
                    store.setResult(value, address.sheet, address.cell)
                    outcome.changed.insert(address)
                }
            } else {
                outcome.stale.insert(address)
            }
            forEachUser(of: address, &concerned) { concerned, user in
                concerned.open[Int(user)] -= 1
                if concerned.open[Int(user)] == 0 { ready.append(user) }
            }
        }
        for place in concerned.places where concerned.open[Int(place)] > 0 {
            if let entry = entries[Int(place)] { outcome.circular.insert(entry.address) }
        }
        return outcome
    }

    /// Each formula that looks at the cell, once.
    private func forEachUser(
        of address: CellAddress, _ concerned: inout Concerned, _ body: (inout Concerned, Int32) -> Void
    ) {
        concerned.round += 1
        var users: [Int32] = []
        index.forEach(address.sheet, address.cell) { place in
            guard concerned.seen[Int(place)] != concerned.round, let entry = entries[Int(place)] else { return }
            guard entry.areas.contains(where: { $0.sheet == address.sheet && $0.range.contains(address.cell) })
            else { return }
            concerned.seen[Int(place)] = concerned.round
            users.append(place)
        }
        for user in users { body(&concerned, user) }
    }

    /// The formulas that have to be calculated again.
    private struct Concerned {
        var places: [Int32] = []
        /// How many other formulas have to come first.
        var open: [Int32]
        var seen: [Int32]
        var round: Int32 = 0
        private var isIn: [Bool]

        init(count: Int) {
            open = Array(repeating: 0, count: count)
            seen = open
            isIn = Array(repeating: false, count: count)
        }

        mutating func add(_ place: Int32) {
            guard !isIn[Int(place)] else { return }
            isIn[Int(place)] = true
            places.append(place)
        }
    }
}
