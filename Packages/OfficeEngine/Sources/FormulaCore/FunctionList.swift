/// What a function needs, and how it calculates.
struct Function: Sendable {
    enum Kind: Sendable {
        /// One value. An area gives the cell in the same row or column.
        case one
        /// An area as it is.
        case area
        /// Also sums inside are calculated for every cell.
        case all
    }

    let count: ClosedRange<Int>
    let kind: @Sendable (Int) -> Kind
    let body: @Sendable (Arguments) throws -> Operand
}

struct FunctionList {
    static let most = 255

    /// Every function that this app can calculate, except those that decide what they calculate at all.
    static let all: [String: Function] = {
        var list = FunctionList()
        addSums(to: &list)
        addMath(to: &list)
        addStatistics(to: &list)
        addLogic(to: &list)
        addConditions(to: &list)
        addInformation(to: &list)
        addLookup(to: &list)
        addTexts(to: &list)
        addDates(to: &list)
        addMoney(to: &list)
        return list.functions
    }()

    private var functions: [String: Function] = [:]

    mutating func addOperand(
        _ name: String, _ count: ClosedRange<Int>, _ kind: @escaping @Sendable (Int) -> Function.Kind = { _ in .one },
        _ body: @escaping @Sendable (Arguments) throws -> Operand
    ) {
        functions[name] = Function(count: count, kind: kind, body: body)
    }

    mutating func add(
        _ name: String, _ count: ClosedRange<Int>, _ kind: @escaping @Sendable (Int) -> Function.Kind = { _ in .one },
        _ body: @escaping @Sendable (Arguments) throws -> CellValue
    ) {
        addOperand(name, count, kind) { .value(try body($0)) }
    }

    mutating func addNumber(
        _ name: String, _ count: ClosedRange<Int>, _ kind: @escaping @Sendable (Int) -> Function.Kind = { _ in .one },
        _ body: @escaping @Sendable (Arguments) throws -> Double
    ) {
        addOperand(name, count, kind) { arguments in
            let number = try body(arguments)
            guard number.isFinite else { throw CellError.number }
            return .value(.number(number))
        }
    }

    mutating func addText(
        _ name: String, _ count: ClosedRange<Int>, _ kind: @escaping @Sendable (Int) -> Function.Kind = { _ in .one },
        _ body: @escaping @Sendable (Arguments) throws -> String
    ) {
        addOperand(name, count, kind) { arguments in
            let text = try body(arguments)
            guard text.utf16.count <= 32_767 else { throw CellError.value }
            return .value(.text(text))
        }
    }

    mutating func addBool(
        _ name: String, _ count: ClosedRange<Int>, _ kind: @escaping @Sendable (Int) -> Function.Kind = { _ in .one },
        _ body: @escaping @Sendable (Arguments) throws -> Bool
    ) {
        addOperand(name, count, kind) { .value(.bool(try body($0))) }
    }

    /// The same function with another name.
    mutating func alias(_ name: String, of other: String) { functions[name] = functions[other] }
}

/// The arguments of one call, with everything that most functions need.
struct Arguments {
    let operands: [Operand]
    let calculator: Calculator

    init(_ operands: [Operand], _ calculator: Calculator) {
        self.operands = operands
        self.calculator = calculator
    }

    var count: Int { operands.count }
    var context: CalculationContext { calculator.context }

    /// There, and not only a comma.
    func has(_ index: Int) -> Bool {
        guard index < operands.count else { return false }
        if case .nothing = operands[index] { return false }
        return true
    }

    /// An error is a value here.
    func value(_ index: Int) throws -> CellValue {
        index < operands.count ? try calculator.single(operands[index]) : .empty
    }

    func number(_ index: Int) throws -> Double { try Coercion.number(value(index)) }

    /// - Parameter usual: when the argument is not there at all.
    func number(_ index: Int, or usual: Double) throws -> Double { index < count ? try number(index) : usual }

    /// Without its decimals.
    func whole(_ index: Int, or usual: Int = 0) throws -> Int {
        let number = try number(index, or: Double(usual)).rounded(.towardZero)
        guard abs(number) < 1e15 else { throw CellError.number }
        return Int(number)
    }

    func text(_ index: Int) throws -> String { try Coercion.text(value(index)) }

    func bool(_ index: Int, or usual: Bool = false) throws -> Bool {
        index < count ? try Coercion.bool(value(index)) : usual
    }

    func block(_ index: Int) throws -> CellBlock {
        switch operands[index] {
        case .area(let area): CellBlock(area, context.source)
        case .table(let table): CellBlock(table)
        case .value(let value): CellBlock(ValueTable(rows: 1, columns: 1, values: [value]))
        case .nothing: CellBlock(ValueTable(rows: 1, columns: 1, values: [.empty]))
        }
    }

    func area(_ index: Int) throws -> CellArea {
        guard case .area(let area) = operands[index] else { throw CellError.value }
        return area
    }

    // MARK: Lists of numbers

    /// All numbers. In areas, texts and TRUE do not count. Written directly they do.
    func forEachNumber(from start: Int = 0, _ body: (Double) throws -> Void) throws {
        for index in start..<max(start, count) {
            switch operands[index] {
            case .nothing: try body(0)
            case .value(let value): try body(Coercion.number(value))
            case .area, .table:
                try block(index).forEach { value in
                    switch value {
                    case .number(let number): try body(number)
                    case .error(let error): throw error
                    default: break
                    }
                }
            }
        }
    }

    func numbers(from start: Int = 0) throws -> [Double] {
        var numbers: [Double] = []
        try forEachNumber(from: start) { numbers.append($0) }
        return numbers
    }

    /// The numbers of one argument.
    func numbers(of index: Int) throws -> [Double] { try Arguments([operands[index]], calculator).numbers() }

    /// Also texts, as 0, and TRUE, as 1.
    func allNumbers() throws -> [Double] {
        var numbers: [Double] = []
        for index in 0..<count {
            guard case .value(let value) = operands[index] else {
                try block(index).forEach { value in
                    if case .text = value { numbers.append(0) } else { numbers.append(try Coercion.number(value)) }
                }
                continue
            }
            numbers.append(try Coercion.number(value))
        }
        return numbers
    }
}
