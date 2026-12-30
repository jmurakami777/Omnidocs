import Foundation

/// Rounding as Excel does it: with the 15 digits that people see, and not with what the computer has in mind.
enum Rounding {
    enum Direction { case nearest, away, toZero }

    static func round(_ number: Double, _ digits: Int, _ direction: Direction) -> Double {
        guard number != 0, number.isFinite, digits < 20 else { return number }
        guard digits > -309 else { return direction == .away ? .infinity : 0 }
        let power = NumberText.power(abs(digits))
        let scaled = (digits >= 0 ? number * power : number / power).rounded15
        guard scaled.isFinite, abs(scaled) < 1e15 else { return abs(number) < 1e15 ? number : number.rounded15 }
        let rule: FloatingPointRoundingRule = switch direction {
        case .nearest: .toNearestOrAwayFromZero
        case .away: .awayFromZero
        case .toZero: .towardZero
        }
        let whole = scaled.rounded(rule)
        return digits >= 0 ? whole / power : whole * power
    }
}

extension FunctionList {
    static func addMath(to list: inout FunctionList) {
        addRounding(to: &list)
        addSteps(to: &list)
        addCurves(to: &list)
        list.addNumber("ABS", 1...1) { abs(try $0.number(0)) }
        list.addNumber("SIGN", 1...1) { arguments in
            let number = try arguments.number(0)
            return number == 0 ? 0 : number < 0 ? -1 : 1
        }
        list.addNumber("MOD", 2...2) { arguments in
            let number = try arguments.number(0), step = try arguments.number(1)
            guard step != 0 else { throw CellError.division }
            return number - step * (number / step).rounded(.down)
        }
        list.addNumber("QUOTIENT", 2...2) { arguments in
            let step = try arguments.number(1)
            guard step != 0 else { throw CellError.division }
            return (try arguments.number(0) / step).rounded(.towardZero)
        }
        list.addNumber("RAND", 0...0) { _ in Double.random(in: 0..<1) }
        list.addNumber("RANDBETWEEN", 2...2) { arguments in
            let low = try arguments.number(0).rounded(.up), high = try arguments.number(1).rounded(.down)
            guard low <= high, abs(low) < 1e15, abs(high) < 1e15 else { throw CellError.number }
            return Double(Int.random(in: Int(low)...Int(high)))
        }
        addWholeNumbers(to: &list)
    }

    // MARK: Rounding

    private static func addRounding(to list: inout FunctionList) {
        list.addNumber("ROUND", 2...2) { Rounding.round(try $0.number(0), try $0.whole(1), .nearest) }
        list.addNumber("ROUNDUP", 2...2) { Rounding.round(try $0.number(0), try $0.whole(1), .away) }
        list.addNumber("ROUNDDOWN", 2...2) { Rounding.round(try $0.number(0), try $0.whole(1), .toZero) }
        list.addNumber("TRUNC", 1...2) { Rounding.round(try $0.number(0), try $0.whole(1), .toZero) }
        list.addNumber("INT", 1...1) { try $0.number(0).rounded15.rounded(.down) }
        list.addNumber("EVEN", 1...1) { away(from: try $0.number(0), isEven: true) }
        list.addNumber("ODD", 1...1) { away(from: try $0.number(0), isEven: false) }
    }

    private static func away(from number: Double, isEven: Bool) -> Double {
        let size = abs(number)
        let rounded = isEven ? 2 * (size / 2).rounded(.up) : 2 * max(0, ((size - 1) / 2).rounded(.up)) + 1
        return number < 0 ? -rounded : rounded
    }

    private static func addSteps(to list: inout FunctionList) {
        list.addNumber("MROUND", 2...2) { arguments in
            let number = try arguments.number(0), step = try arguments.number(1)
            guard step != 0, number != 0 else { return 0 }
            guard (number < 0) == (step < 0) else { throw CellError.number }
            return (number / step).rounded15.rounded(.toNearestOrAwayFromZero) * step
        }
        list.addNumber("CEILING", 2...2) { arguments in
            let number = try arguments.number(0), step = try arguments.number(1)
            guard step != 0 else { return 0 }
            guard number <= 0 || step > 0 else { throw CellError.number }
            return (number / step).rounded15.rounded(.up) * step
        }
        list.addNumber("FLOOR", 2...2) { arguments in
            let number = try arguments.number(0), step = try arguments.number(1)
            guard number != 0 else { return 0 }
            guard step != 0 else { throw CellError.division }
            guard number <= 0 || step > 0 else { throw CellError.number }
            return (number / step).rounded15.rounded(.down) * step
        }
        list.addNumber("CEILING.MATH", 1...3) { arguments in
            let number = try arguments.number(0), step = abs(try arguments.number(1, or: 1))
            guard step != 0 else { return 0 }
            let isAway = try arguments.number(2, or: 0) != 0 && number < 0
            return (number / step).rounded15.rounded(isAway ? .down : .up) * step
        }
        list.addNumber("FLOOR.MATH", 1...3) { arguments in
            let number = try arguments.number(0), step = abs(try arguments.number(1, or: 1))
            guard step != 0 else { return 0 }
            let isToZero = try arguments.number(2, or: 0) != 0 && number < 0
            return (number / step).rounded15.rounded(isToZero ? .up : .down) * step
        }
    }

    // MARK: Curves

    private static func addCurves(to list: inout FunctionList) {
        list.addNumber("POWER", 2...2) { try Coercion.power($0.number(0), $0.number(1)) }
        list.addNumber("SQRT", 1...1) { try positive($0.number(0), orZero: true).squareRoot() }
        list.addNumber("EXP", 1...1) { exp(try $0.number(0)) }
        list.addNumber("LN", 1...1) { log(try positive($0.number(0))) }
        list.addNumber("LOG10", 1...1) { log10(try positive($0.number(0))) }
        list.addNumber("LOG", 1...2) { arguments in
            let number = try positive(arguments.number(0)), base = try positive(arguments.number(1, or: 10))
            guard base != 1 else { throw CellError.division }
            return base == 10 ? log10(number) : base == 2 ? log2(number) : log(number) / log(base)
        }
        list.addNumber("PI", 0...0) { _ in Double.pi }
        list.addNumber("SIN", 1...1) { sin(try $0.number(0)) }
        list.addNumber("COS", 1...1) { cos(try $0.number(0)) }
        list.addNumber("TAN", 1...1) { tan(try $0.number(0)) }
        list.addNumber("ASIN", 1...1) { asin(try $0.number(0)) }
        list.addNumber("ACOS", 1...1) { acos(try $0.number(0)) }
        list.addNumber("ATAN", 1...1) { atan(try $0.number(0)) }
        list.addNumber("ATAN2", 2...2) { arguments in
            let x = try arguments.number(0), y = try arguments.number(1)
            guard x != 0 || y != 0 else { throw CellError.division }
            return atan2(y, x)
        }
        list.addNumber("DEGREES", 1...1) { try $0.number(0) * 180 / .pi }
        list.addNumber("RADIANS", 1...1) { try $0.number(0) * .pi / 180 }
    }

    private static func positive(_ number: Double, orZero: Bool = false) throws -> Double {
        guard number > 0 || orZero && number == 0 else { throw CellError.number }
        return number
    }

    // MARK: Whole numbers

    private static func addWholeNumbers(to list: inout FunctionList) {
        list.addNumber("FACT", 1...1) { arguments in
            let number = try arguments.whole(0)
            guard (0...170).contains(number) else { throw CellError.number }
            return stride(from: 2, through: Double(number), by: 1).reduce(1, *)
        }
        list.addNumber("COMBIN", 2...2) { arguments in
            let all = try arguments.whole(0), chosen = try arguments.whole(1)
            guard all >= 0, chosen >= 0, chosen <= all else { throw CellError.number }
            var result = 1.0
            for step in 0..<min(chosen, all - chosen, 100_000) {
                result = result * Double(all - step) / Double(step + 1)
            }
            return result.rounded()
        }
        list.addNumber("GCD", 1...most, { _ in .area }) { try wholes($0).reduce(0, divisor) }
        list.addNumber("LCM", 1...most, { _ in .area }) { arguments in
            try wholes(arguments).reduce(1) { left, right in
                guard left != 0, right != 0 else { return 0 }
                return left / divisor(left, right) * right
            }
        }
    }

    private static func wholes(_ arguments: Arguments) throws -> [Double] {
        try arguments.numbers().map { number in
            guard number >= 0, number < 0x1p53 else { throw CellError.number }
            return number.rounded(.down)
        }
    }

    private static func divisor(_ left: Double, _ right: Double) -> Double {
        var (left, right) = (left, right)
        while right != 0 { (left, right) = (right, left.truncatingRemainder(dividingBy: right)) }
        return left
    }
}
