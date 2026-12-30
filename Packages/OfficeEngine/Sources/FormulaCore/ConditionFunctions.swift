/// Cells that fulfil several conditions at the same place.
private struct Selection {
    let conditions: [(block: CellBlock, criterion: Criterion)]

    /// - Parameter pairs: the first argument of each area with its condition behind it.
    init(_ arguments: Arguments, pairs: [Int]) throws {
        conditions = try pairs.map { (try arguments.block($0), Criterion(try arguments.value($0 + 1))) }
        guard conditions.allSatisfy({ $0.block.rows == rows && $0.block.columns == columns }) else {
            throw CellError.value
        }
    }

    var rows: Int { conditions[0].block.rows }
    var columns: Int { conditions[0].block.columns }

    /// - Parameter values: its size does not matter, only its first cell.
    func forEach(_ values: CellBlock?, _ body: (CellValue) throws -> Void) rethrows {
        let blocks = conditions.map(\.block)
        let usedRows = min(rows, max(blocks.map(\.usedRows).max() ?? 0, values?.usedRows ?? 0))
        let usedColumns = min(columns, max(blocks.map(\.usedColumns).max() ?? 0, values?.usedColumns ?? 0))
        for row in 0..<usedRows {
            for column in 0..<usedColumns
            where conditions.allSatisfy({ $0.criterion.matches($0.block[row, column]) }) {
                try body(values?[row, column] ?? .empty)
            }
        }
    }

    func count() -> Int {
        var count = 0
        forEach(nil) { _ in count += 1 }
        // Everything below is empty, and that can be what is wanted.
        let blocks = conditions.map(\.block)
        let usedRows = blocks.map(\.usedRows).max() ?? 0, usedColumns = blocks.map(\.usedColumns).max() ?? 0
        let fitsEmpty = conditions.allSatisfy { $0.criterion.matches(.empty) }
        return count + (fitsEmpty ? rows * columns - usedRows * usedColumns : 0)
    }

    func numbers(_ values: CellBlock) throws -> [Double] {
        var numbers: [Double] = []
        try forEach(values) { value in
            switch value {
            case .number(let number): numbers.append(number)
            case .error(let error): throw error
            default: break
            }
        }
        return numbers
    }
}

extension FunctionList {
    /// Areas and conditions take turns.
    private static let pairs: @Sendable (Int) -> Function.Kind = { $0.isMultiple(of: 2) ? .area : .one }
    /// The same behind an area with the values.
    private static let valuesAndPairs: @Sendable (Int) -> Function.Kind = {
        $0 == 0 || !$0.isMultiple(of: 2) ? .area : .one
    }

    static func addConditions(to list: inout FunctionList) {
        list.addNumber("COUNTIF", 2...2, pairs) { Double(try Selection($0, pairs: [0]).count()) }
        list.addNumber("COUNTIFS", 2...most, pairs) { arguments in
            Double(try Selection(arguments, pairs: try starts(arguments, from: 0)).count())
        }
        list.addNumber("SUMIF", 2...3, pairs) { try single($0).reduce(0, +) }
        list.addNumber("AVERAGEIF", 2...3, pairs) { try average(single($0)) }
        list.addNumber("SUMIFS", 3...most, valuesAndPairs) { try several($0).reduce(0, +) }
        list.addNumber("AVERAGEIFS", 3...most, valuesAndPairs) { try average(several($0)) }
        list.addNumber("MAXIFS", 3...most, valuesAndPairs) { try several($0).max() ?? 0 }
        list.addNumber("MINIFS", 3...most, valuesAndPairs) { try several($0).min() ?? 0 }
    }

    private static func starts(_ arguments: Arguments, from first: Int) throws -> [Int] {
        guard (arguments.count - first).isMultiple(of: 2) else { throw CellError.value }
        return Array(stride(from: first, to: arguments.count, by: 2))
    }

    private static func single(_ arguments: Arguments) throws -> [Double] {
        let selection = try Selection(arguments, pairs: [0])
        guard arguments.has(2) else { return try selection.numbers(try arguments.block(0)) }
        // The values begin in the first cell, and have the size of the other area.
        let start = try arguments.area(2)
        let end = CellPosition(
            row: min(start.range.start.row + selection.rows, CellPosition.rows) - 1,
            column: min(start.range.start.column + selection.columns, CellPosition.columns) - 1
        )
        let area = CellArea(sheet: start.sheet, range: CellRange(start.range.start, end))
        return try selection.numbers(CellBlock(area, arguments.context.source))
    }

    private static func several(_ arguments: Arguments) throws -> [Double] {
        let selection = try Selection(arguments, pairs: starts(arguments, from: 1)), values = try arguments.block(0)
        guard values.rows == selection.rows, values.columns == selection.columns else { throw CellError.value }
        return try selection.numbers(values)
    }

    // MARK: Questions about a value

    static func addInformation(to list: inout FunctionList) {
        list.addBool("ISBLANK", 1...1) { try $0.value(0) == .empty }
        list.addBool("ISNUMBER", 1...1) { if case .number = try $0.value(0) { true } else { false } }
        list.addBool("ISTEXT", 1...1) { if case .text = try $0.value(0) { true } else { false } }
        list.addBool("ISNONTEXT", 1...1) { if case .text = try $0.value(0) { false } else { true } }
        list.addBool("ISLOGICAL", 1...1) { if case .bool = try $0.value(0) { true } else { false } }
        list.addBool("ISERROR", 1...1) { if case .error = try $0.value(0) { true } else { false } }
        list.addBool("ISNA", 1...1) { try $0.value(0) == .error(.missing) }
        list.addBool("ISERR", 1...1) { arguments in
            guard case .error(let error) = try arguments.value(0) else { return false }
            return error != .missing
        }
        list.addBool("ISEVEN", 1...1) { try $0.whole(0).isMultiple(of: 2) }
        list.addBool("ISODD", 1...1) { !(try $0.whole(0).isMultiple(of: 2)) }
        list.addBool("ISREF", 1...1, { _ in .area }) { if case .area = $0.operands[0] { true } else { false } }
        list.addBool("ISFORMULA", 1...1, { _ in .area }) { arguments in
            let area = try arguments.area(0)
            return arguments.context.source.isFormula(area.sheet, area.range.start)
        }
        list.add("NA", 0...0) { _ in .error(.missing) }
        list.add("N", 1...1) { arguments in
            let value = try arguments.value(0)
            switch value {
            case .number, .error: return value
            case .bool(let bool): return .number(bool ? 1 : 0)
            case .empty, .text: return .number(0)
            }
        }
        list.add("T", 1...1) { arguments in
            let value = try arguments.value(0)
            switch value {
            case .text, .error: return value
            default: return .text("")
            }
        }
        list.addNumber("TYPE", 1...1) { arguments in
            switch try arguments.value(0) {
            case .number, .empty: 1
            case .text: 2
            case .bool: 4
            case .error: 16
            }
        }
        list.addNumber("ERROR.TYPE", 1...1) { arguments in
            guard case .error(let error) = try arguments.value(0), let type = error.type else {
                throw CellError.missing
            }
            return type
        }
        list.addBool("NOT", 1...1) { !(try $0.bool(0)) }
    }
}
