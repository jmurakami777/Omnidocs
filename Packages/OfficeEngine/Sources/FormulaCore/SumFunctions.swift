import Foundation

extension FunctionList {
    private static let areas: @Sendable (Int) -> Function.Kind = { _ in .area }

    static func addSums(to list: inout FunctionList) {
        list.addNumber("SUM", 1...most, areas) { arguments in
            var sum = 0.0
            try arguments.forEachNumber { sum += $0 }
            return sum
        }
        list.addNumber("PRODUCT", 1...most, areas) { arguments in
            let numbers = try arguments.numbers()
            return numbers.isEmpty ? 0 : numbers.reduce(1, *)
        }
        list.addNumber("SUMSQ", 1...most, areas) { try $0.numbers().reduce(0) { $0 + $1 * $1 } }
        list.addNumber("AVERAGE", 1...most, areas) { try average($0.numbers()) }
        list.addNumber("AVERAGEA", 1...most, areas) { try average($0.allNumbers()) }
        list.addNumber("MIN", 1...most, areas) { try $0.numbers().min() ?? 0 }
        list.addNumber("MAX", 1...most, areas) { try $0.numbers().max() ?? 0 }
        list.addNumber("MINA", 1...most, areas) { try $0.allNumbers().min() ?? 0 }
        list.addNumber("MAXA", 1...most, areas) { try $0.allNumbers().max() ?? 0 }
        addCounts(to: &list)
        list.addNumber("SUMPRODUCT", 1...most, { _ in .all }) { try sumOfProducts($0) }
        list.addNumber("SUBTOTAL", 2...most, { $0 == 0 ? .one : .area }) { try subtotal($0) }
    }

    static func average(_ numbers: [Double]) throws -> Double {
        guard !numbers.isEmpty else { throw CellError.division }
        return numbers.reduce(0, +) / Double(numbers.count)
    }

    // MARK: Counting

    private static func addCounts(to list: inout FunctionList) {
        list.addNumber("COUNT", 1...most, areas) { arguments in
            var count = 0
            for index in 0..<arguments.count {
                switch arguments.operands[index] {
                case .nothing: count += 1
                case .value(let value): if (try? Coercion.number(value)) != nil { count += 1 }
                case .area, .table:
                    try arguments.block(index).forEach { if case .number = $0 { count += 1 } }
                }
            }
            return Double(count)
        }
        list.addNumber("COUNTA", 1...most, areas) { arguments in
            var count = 0
            for index in 0..<arguments.count {
                switch arguments.operands[index] {
                case .nothing, .value: count += 1
                case .area, .table: try arguments.block(index).forEach { _ in count += 1 }
                }
            }
            return Double(count)
        }
        list.addNumber("COUNTBLANK", 1...1, areas) { arguments in
            let block = try arguments.block(0)
            var filled = 0
            block.forEach { if $0 != .text("") { filled += 1 } }
            return Double(block.rows * block.columns - filled)
        }
    }

    // MARK: Products

    private static func sumOfProducts(_ arguments: Arguments) throws -> Double {
        let blocks = try (0..<arguments.count).map { try arguments.block($0) }
        guard blocks.allSatisfy({ $0.rows == blocks[0].rows && $0.columns == blocks[0].columns }) else {
            throw CellError.value
        }
        var sum = 0.0
        // Below the shortest one everything is 0.
        let rows = blocks.map(\.usedRows).min() ?? 0, columns = blocks.map(\.usedColumns).min() ?? 0
        guard rows * columns <= Calculator.largestTable else { throw CellError.number }
        for row in 0..<rows {
            for column in 0..<columns {
                var product = 1.0
                for block in blocks {
                    switch block[row, column] {
                    case .number(let number): product *= number
                    case .error(let error): throw error
                    default: product = 0
                    }
                }
                sum += product
            }
        }
        return sum
    }

    // MARK: Subtotal

    private static func subtotal(_ arguments: Arguments) throws -> Double {
        let kind = try arguments.whole(0), source = arguments.context.source
        let skipsHidden = kind > 100, function = skipsHidden ? kind - 100 : kind
        var numbers: [Double] = [], filled = 0
        for index in 1..<arguments.count {
            let area = try arguments.area(index)
            var row = -1, isHidden = false
            try source.forEach(area.sheet, in: area.range) { cell, value in
                if cell.row != row {
                    row = cell.row
                    isHidden = source.isHidden(area.sheet, row: row, byFilterOnly: !skipsHidden)
                }
                if isHidden || source.isSubtotal(area.sheet, cell) { return }
                filled += 1
                switch value {
                case .number(let number): numbers.append(number)
                case .error(let error) where function != 2 && function != 3: throw error
                default: break
                }
            }
        }
        switch function {
        case 1: return try average(numbers)
        case 2: return Double(numbers.count)
        case 3: return Double(filled)
        case 4: return numbers.max() ?? 0
        case 5: return numbers.min() ?? 0
        case 6: return numbers.isEmpty ? 0 : numbers.reduce(1, *)
        case 7: return try variance(numbers, isSample: true).squareRoot()
        case 8: return try variance(numbers, isSample: false).squareRoot()
        case 9: return numbers.reduce(0, +)
        case 10: return try variance(numbers, isSample: true)
        case 11: return try variance(numbers, isSample: false)
        default: throw CellError.value
        }
    }
}
