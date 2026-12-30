import Foundation

/// Calculates one formula.
struct Calculator {
    /// Where one value is needed, an area gives the cell in the same row or column.
    /// `areas` leaves an area as it is, but not inside of a sum such as A1:A3*2.
    /// `all` calculates with every cell, as SUMPRODUCT does.
    enum Mode { case one, areas, all }

    private static let deepest = 64

    let context: CalculationContext
    private var depth = 0

    init(_ context: CalculationContext) { self.context = context }

    /// Never fails: an error is a value too.
    func result(of formula: Formula) -> CellValue {
        do {
            let value = try single(operand(formula, .one))
            return value == .empty ? .number(0) : Self.checked(snapped(value, formula))
        } catch let error as CellError {
            return .error(error)
        } catch {
            return .error(.value)
        }
    }

    private static func checked(_ value: CellValue) -> CellValue {
        if case .number(let number) = value, !number.isFinite { return .error(.number) }
        return value
    }

    /// 0.1+0.2-0.3 is 0 in Excel, but only when this is the last step.
    private func snapped(_ value: CellValue, _ formula: Formula) -> CellValue {
        guard case .pair(let sign, _, let last) = formula, sign == .plus || sign == .minus else { return value }
        guard case .number(let sum) = value, sum != 0 else { return value }
        guard let size = try? number(single(operand(last, .one))), abs(sum) < abs(size) * 0x1p-49 else { return value }
        return .number(0)
    }

    // MARK: Parts

    func operand(_ formula: Formula, _ mode: Mode) throws -> Operand {
        switch formula {
        case .value(let value): return .value(value)
        case .nothing: return .nothing
        case .reference(let reference): return try given(area(reference), mode)
        case .name(let name, let sheet): return try named(name, sheet, mode)
        case .table(let name, let part):
            let row = context.cell.row
            guard let area = context.source.table(name, part: part, sheet: context.sheet, row: row) else {
                throw CellError.reference
            }
            return try given(area, mode)
        case .negative(let part): return try each(part, mode) { .number(-(try number($0))) }
        case .positive(let part): return try operand(part, mode)
        case .percent(let part): return try each(part, mode) { .number(try number($0) / 100) }
        case .list(let rows):
            return .table(ValueTable(rows: rows.count, columns: rows[0].count, values: rows.flatMap { $0 }))
        case .group(let part): return try operand(part, mode)
        case .pair(.range, let left, let right): return try given(joined(left, right), mode)
        case .pair(.overlap, let left, let right): return try given(overlap(left, right), mode)
        case .pair: return try chain(formula, mode)
        case .call(let name, let arguments): return try call(name, arguments, mode)
        }
    }

    private func given(_ area: CellArea, _ mode: Mode) throws -> Operand {
        mode == .one ? .value(try intersection(area)) : .area(area)
    }

    func area(_ reference: CellReference) throws -> CellArea {
        guard let name = reference.sheet else { return CellArea(sheet: context.sheet, range: reference.range) }
        guard let sheet = context.source.sheet(named: name) else { throw CellError.reference }
        return CellArea(sheet: sheet, range: reference.range)
    }

    private func intersection(_ area: CellArea) throws -> CellValue {
        let range = area.range, cell = context.cell
        if range.count == 1 { return context.source.value(area.sheet, range.start) }
        if range.columns.count == 1, range.rows.contains(cell.row) {
            return context.source.value(area.sheet, CellPosition(row: cell.row, column: range.columns.lowerBound))
        }
        if range.rows.count == 1, range.columns.contains(cell.column) {
            return context.source.value(area.sheet, CellPosition(row: range.rows.lowerBound, column: cell.column))
        }
        throw CellError.value
    }

    private func named(_ name: String, _ owner: String?, _ mode: Mode) throws -> Operand {
        let sheet = try owner.map { name throws(CellError) in
            guard let sheet = context.source.sheet(named: name) else { throw .reference }
            return sheet
        } ?? context.sheet
        guard let formula = context.source.definition(name, sheet: sheet), depth < Self.deepest else {
            throw CellError.name
        }
        var inner = self
        inner.depth += 1
        return try inner.operand(formula, mode)
    }

    private func areaOnly(_ formula: Formula) throws -> CellArea {
        guard case .area(let area) = try operand(formula, .areas) else { throw CellError.value }
        return area
    }

    private func joined(_ left: Formula, _ right: Formula) throws -> CellArea {
        let left = try areaOnly(left), right = try areaOnly(right)
        guard left.sheet == right.sheet else { throw CellError.value }
        return CellArea(sheet: left.sheet, range: left.range.union(right.range))
    }

    private func overlap(_ left: Formula, _ right: Formula) throws -> CellArea {
        let left = try areaOnly(left), right = try areaOnly(right)
        guard left.sheet == right.sheet else { throw CellError.value }
        guard let range = left.range.overlap(right.range) else { throw CellError.null }
        return CellArea(sheet: left.sheet, range: range)
    }

    // MARK: Values

    /// - Returns: an error as a value, because some functions want to see it.
    func single(_ operand: Operand) throws -> CellValue {
        switch operand {
        case .value(let value): value
        case .area(let area): try intersection(area)
        case .table(let table): table.values.first ?? .empty
        case .nothing: .empty
        }
    }

    func number(_ value: CellValue) throws -> Double { try Coercion.number(value) }

    // MARK: Signs

    private func inner(_ mode: Mode) -> Mode { mode == .all ? .all : .one }

    /// Areas become tables when every cell counts.
    private func part(_ formula: Formula, _ mode: Mode) throws -> Operand {
        let operand = try operand(formula, inner(mode))
        guard case .area(let area) = operand else { return operand }
        return area.range.count == 1 ? .value(context.source.value(area.sheet, area.range.start)) : try table(area)
    }

    static let largestTable = 4_000_000

    func table(_ area: CellArea) throws -> Operand {
        let block = CellBlock(area, context.source)
        // Whole columns end where the sheet ends.
        let rows = block.rows == CellPosition.rows ? max(1, block.usedRows) : block.rows
        let columns = block.columns == CellPosition.columns ? max(1, block.usedColumns) : block.columns
        guard rows * columns <= Self.largestTable else { throw CellError.number }
        var values = [CellValue](repeating: .empty, count: rows * columns)
        let start = area.range.start
        let range = CellRange(start, CellPosition(row: start.row + rows - 1, column: start.column + columns - 1))
        context.source.forEach(area.sheet, in: range) { cell, value in
            values[(cell.row - start.row) * columns + cell.column - start.column] = value
        }
        return .table(ValueTable(rows: rows, columns: columns, values: values))
    }

    private func each(
        _ formula: Formula, _ mode: Mode, _ change: (CellValue) throws -> CellValue
    ) throws -> Operand {
        let part = try part(formula, mode)
        guard case .table(var table) = part else { return .value(try change(single(part))) }
        table.values = table.values.map { value in Self.caught { try change(value) } }
        return .table(table)
    }

    static func caught(_ work: () throws -> CellValue) -> CellValue {
        do {
            return try work()
        } catch let error as CellError {
            return .error(error)
        } catch {
            return .error(.value)
        }
    }

    /// From left to right, and not from the outside to the inside: a long sum would need too much memory.
    private func chain(_ formula: Formula, _ mode: Mode) throws -> Operand {
        var steps: [(sign: Formula.Sign, right: Formula)] = [], first = formula
        while case .pair(let sign, let left, let right) = first, sign != .range, sign != .overlap {
            steps.append((sign, right))
            first = left
        }
        var result = try part(first, mode)
        for step in steps.reversed() { result = try pair(step.sign, result, part(step.right, mode)) }
        return result
    }

    private func pair(_ sign: Formula.Sign, _ left: Operand, _ right: Operand) throws -> Operand {
        let first = Self.table(left), second = Self.table(right)
        guard first != nil || second != nil else {
            return .value(try Self.calculated(sign, single(left), single(right)))
        }
        let one = try first ?? ValueTable(rows: 1, columns: 1, values: [single(left)])
        let other = try second ?? ValueTable(rows: 1, columns: 1, values: [single(right)])
        let rows = max(one.rows, other.rows), columns = max(one.columns, other.columns)
        // A long row and a long column together make a very large table.
        guard rows * columns <= Self.largestTable else { throw CellError.number }
        var values: [CellValue] = []
        values.reserveCapacity(rows * columns)
        for row in 0..<rows {
            for column in 0..<columns {
                values.append(Self.caught {
                    try Self.calculated(sign, one.value(row, column), other.value(row, column))
                })
            }
        }
        return .table(ValueTable(rows: rows, columns: columns, values: values))
    }

    static func table(_ operand: Operand) -> ValueTable? {
        if case .table(let table) = operand { table } else { nil }
    }

    private static func calculated(_ sign: Formula.Sign, _ left: CellValue, _ right: CellValue) throws -> CellValue {
        switch sign {
        case .plus: return .number(try Coercion.number(left) + Coercion.number(right))
        case .minus: return .number(try Coercion.number(left) - Coercion.number(right))
        case .times: return .number(try finite(Coercion.number(left) * Coercion.number(right)))
        case .divided:
            let top = try Coercion.number(left), bottom = try Coercion.number(right)
            guard bottom != 0 else { throw CellError.division }
            return .number(try finite(top / bottom))
        case .power: return .number(try Coercion.power(Coercion.number(left), Coercion.number(right)))
        case .join: return .text(try Coercion.text(left) + Coercion.text(right))
        case .range, .overlap: throw CellError.value
        case .equal, .different, .less, .more, .atMost, .atLeast:
            if case .error(let error) = left { throw error }
            if case .error(let error) = right { throw error }
            let order = left.compared(to: right) ?? 0
            return .bool(Self.isTrue(sign, order))
        }
    }

    private static func isTrue(_ sign: Formula.Sign, _ order: Int) -> Bool {
        switch sign {
        case .equal: order == 0
        case .different: order != 0
        case .less: order < 0
        case .more: order > 0
        case .atMost: order <= 0
        default: order >= 0
        }
    }

    private static func finite(_ number: Double) throws -> Double {
        guard number.isFinite else { throw CellError.number }
        return number
    }

    // MARK: Functions

    private func call(_ name: String, _ arguments: [Formula], _ mode: Mode) throws -> Operand {
        let result = try called(name, arguments, mode)
        // Some functions give cells back, such as INDEX.
        if mode == .one, case .area(let area) = result { return .value(try intersection(area)) }
        return result
    }

    private func called(_ name: String, _ arguments: [Formula], _ mode: Mode) throws -> Operand {
        if let choice = ChoiceFunctions.all[name] {
            guard choice.count.contains(arguments.count) else { throw CellError.name }
            return try choice.body(self, arguments, mode)
        }
        guard let function = FunctionList.all[name], function.count.contains(arguments.count) else {
            throw CellError.name
        }
        let isAll = mode == .all
        var operands: [Operand] = [], lifted: [Int] = []
        operands.reserveCapacity(arguments.count)
        for (index, argument) in arguments.enumerated() {
            switch function.kind(index) {
            case .one:
                let operand = try part(argument, mode)
                if case .table = operand { lifted.append(index) }
                operands.append(operand)
            case .area: operands.append(try operand(argument, isAll ? .all : .areas))
            case .all: operands.append(try operand(argument, .all))
            }
        }
        guard !lifted.isEmpty else { return try function.body(Arguments(operands, self)) }
        return try spread(function, operands, lifted)
    }

    /// Calculates a function once for each cell of its arguments.
    private func spread(_ function: Function, _ operands: [Operand], _ lifted: [Int]) throws -> Operand {
        let tables = lifted.compactMap { Self.table(operands[$0]) }
        let rows = tables.map(\.rows).max() ?? 1, columns = tables.map(\.columns).max() ?? 1
        var values: [CellValue] = [], current = operands
        for row in 0..<rows {
            for column in 0..<columns {
                for (index, table) in zip(lifted, tables) { current[index] = .value(table.value(row, column)) }
                values.append(Self.caught { try single(function.body(Arguments(current, self))) })
            }
        }
        return .table(ValueTable(rows: rows, columns: columns, values: values))
    }
}

/// How one kind of value becomes another.
enum Coercion {
    static func number(_ value: CellValue) throws -> Double {
        switch value {
        case .empty: return 0
        case .number(let number): return number
        case .bool(let bool): return bool ? 1 : 0
        case .error(let error): throw error
        case .text(let text):
            guard let reading = NumberText.read(text) else { throw CellError.value }
            return reading.number
        }
    }

    static func text(_ value: CellValue) throws -> String {
        if case .error(let error) = value { throw error }
        return value.text
    }

    static func bool(_ value: CellValue) throws -> Bool {
        switch value {
        case .empty: return false
        case .number(let number): return number != 0
        case .bool(let bool): return bool
        case .error(let error): throw error
        case .text(let text):
            switch text.uppercased() {
            case "TRUE": return true
            case "FALSE": return false
            default: throw CellError.value
            }
        }
    }

    static func power(_ base: Double, _ exponent: Double) throws -> Double {
        if base == 0 {
            guard exponent != 0 else { throw CellError.number }
            guard exponent > 0 else { throw CellError.division }
        }
        var result = pow(base, exponent)
        if result.isNaN, base < 0 {
            // Excel knows the odd roots of negative numbers.
            let root = 1 / exponent
            if abs(root - root.rounded()) < 1e-9, abs(root.rounded().truncatingRemainder(dividingBy: 2)) == 1 {
                result = -pow(-base, exponent)
            }
        }
        guard result.isFinite else { throw CellError.number }
        return result
    }
}
