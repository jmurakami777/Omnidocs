/// A function that decides by itself which of its arguments it calculates.
struct ChoiceFunction: Sendable {
    let count: ClosedRange<Int>
    let body: @Sendable (Calculator, [Formula], Calculator.Mode) throws -> Operand
}

enum ChoiceFunctions {
    static let all: [String: ChoiceFunction] = [
        "IF": ChoiceFunction(count: 2...3) { calculator, arguments, mode in
            let isTrue = try Coercion.bool(calculator.value(of: arguments[0]))
            if isTrue { return try calculator.operand(arguments[1], mode) }
            return arguments.count > 2 ? try calculator.operand(arguments[2], mode) : .value(.bool(false))
        },
        "IFERROR": ChoiceFunction(count: 2...2) { try instead($0, $1, $2) { _ in true } },
        "IFNA": ChoiceFunction(count: 2...2) { try instead($0, $1, $2) { $0 == .missing } },
        "IFS": ChoiceFunction(count: 2...FunctionList.most) { calculator, arguments, mode in
            for index in stride(from: 0, to: arguments.count - 1, by: 2)
            where try Coercion.bool(calculator.value(of: arguments[index])) {
                return try calculator.operand(arguments[index + 1], mode)
            }
            throw CellError.missing
        },
        "SWITCH": ChoiceFunction(count: 3...FunctionList.most) { calculator, arguments, mode in
            let wanted = try calculator.value(of: arguments[0])
            if case .error(let error) = wanted { throw error }
            for index in stride(from: 1, to: arguments.count - 1, by: 2)
            where try wanted.isSame(as: calculator.value(of: arguments[index])) {
                return try calculator.operand(arguments[index + 1], mode)
            }
            guard arguments.count.isMultiple(of: 2), let other = arguments.last else { throw CellError.missing }
            return try calculator.operand(other, mode)
        },
        "CHOOSE": ChoiceFunction(count: 2...FunctionList.most) { calculator, arguments, mode in
            let number = try Coercion.number(calculator.value(of: arguments[0]))
            guard number >= 1, number < Double(arguments.count) else { throw CellError.value }
            return try calculator.operand(arguments[Int(number)], mode)
        },
    ]

    private static func instead(
        _ calculator: Calculator, _ arguments: [Formula], _ mode: Calculator.Mode, when: (CellError) -> Bool
    ) throws -> Operand {
        let value = Calculator.caught { try calculator.value(of: arguments[0]) }
        if case .error(let error) = value, when(error) { return try calculator.operand(arguments[1], mode) }
        return .value(value)
    }
}

extension Calculator {
    /// One value. An error is one, too, when a cell has it.
    fileprivate func value(of formula: Formula) throws -> CellValue { try single(operand(formula, .one)) }
}

extension CellValue {
    /// Of the same kind, and without a difference that Excel sees.
    func isSame(as other: CellValue) -> Bool {
        switch (self, other) {
        case (.number, .number), (.text, .text), (.bool, .bool): compared(to: other) == 0
        case (.empty, .number), (.number, .empty): compared(to: other) == 0
        default: self == other
        }
    }
}

// MARK: TRUE and FALSE

extension FunctionList {
    static func addLogic(to list: inout FunctionList) {
        list.addBool("AND", 1...most, { _ in .area }) { try truths($0).allSatisfy(\.self) }
        list.addBool("OR", 1...most, { _ in .area }) { try truths($0).contains(true) }
        list.addBool("XOR", 1...most, { _ in .area }) { !(try truths($0).count(where: \.self).isMultiple(of: 2)) }
        list.addBool("TRUE", 0...0) { _ in true }
        list.addBool("FALSE", 0...0) { _ in false }
    }

    /// Texts do not count, except for the words TRUE and FALSE that stand in the formula itself.
    private static func truths(_ arguments: Arguments) throws -> [Bool] {
        var truths: [Bool] = []
        for index in 0..<arguments.count {
            switch arguments.operands[index] {
            case .nothing: truths.append(false)
            case .value(.text(let text)): if let bool = try? Coercion.bool(.text(text)) { truths.append(bool) }
            case .value(let value): truths.append(try Coercion.bool(value))
            case .area, .table:
                try arguments.block(index).forEach { value in
                    if case .text = value { return }
                    truths.append(try Coercion.bool(value))
                }
            }
        }
        guard !truths.isEmpty else { throw CellError.value }
        return truths
    }
}
