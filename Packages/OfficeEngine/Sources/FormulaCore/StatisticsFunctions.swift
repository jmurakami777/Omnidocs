import Foundation

extension FunctionList {
    private static let areas: @Sendable (Int) -> Function.Kind = { _ in .area }
    private static let firstArea: @Sendable (Int) -> Function.Kind = { $0 == 0 ? .area : .one }

    static func variance(_ numbers: [Double], isSample: Bool) throws -> Double {
        let count = Double(numbers.count) - (isSample ? 1 : 0)
        guard count > 0 else { throw CellError.division }
        let middle = numbers.reduce(0, +) / Double(numbers.count)
        return numbers.reduce(0) { $0 + ($1 - middle) * ($1 - middle) } / count
    }

    static func addStatistics(to list: inout FunctionList) {
        list.addNumber("VAR", 1...most, areas) { try variance($0.numbers(), isSample: true) }
        list.addNumber("VARP", 1...most, areas) { try variance($0.numbers(), isSample: false) }
        list.addNumber("STDEV", 1...most, areas) { try variance($0.numbers(), isSample: true).squareRoot() }
        list.addNumber("STDEVP", 1...most, areas) { try variance($0.numbers(), isSample: false).squareRoot() }
        list.alias("VAR.S", of: "VAR")
        list.alias("VAR.P", of: "VARP")
        list.alias("STDEV.S", of: "STDEV")
        list.alias("STDEV.P", of: "STDEVP")
        list.addNumber("MEDIAN", 1...most, areas) { try quantile($0.numbers(), 0.5) }
        list.addNumber("PERCENTILE", 2...2, firstArea) { try quantile($0.numbers(of: 0), $0.number(1)) }
        list.addNumber("QUARTILE", 2...2, firstArea) { arguments in
            try quantile(arguments.numbers(of: 0), Double(arguments.whole(1)) / 4)
        }
        list.alias("PERCENTILE.INC", of: "PERCENTILE")
        list.alias("QUARTILE.INC", of: "QUARTILE")
        list.addNumber("LARGE", 2...2, firstArea) { try place($0) { $0 > $1 } }
        list.addNumber("SMALL", 2...2, firstArea) { try place($0) { $0 < $1 } }
        list.addNumber("MODE", 1...most, areas) { try mostFrequent($0.numbers()) }
        list.alias("MODE.SNGL", of: "MODE")
        list.addNumber("RANK", 2...3, { $0 == 1 ? .area : .one }) { arguments in
            let number = try arguments.number(0), numbers = try arguments.numbers(of: 1)
            guard numbers.contains(number) else { throw CellError.missing }
            let isRising = try arguments.number(2, or: 0) != 0
            return Double(numbers.count { isRising ? $0 < number : $0 > number } + 1)
        }
        list.alias("RANK.EQ", of: "RANK")
    }

    private static func quantile(_ numbers: [Double], _ part: Double) throws -> Double {
        guard !numbers.isEmpty, (0...1).contains(part) else { throw CellError.number }
        let sorted = numbers.sorted(), place = part * Double(sorted.count - 1)
        let index = Int(place), rest = place - Double(index)
        return rest == 0 ? sorted[index] : sorted[index] + rest * (sorted[index + 1] - sorted[index])
    }

    private static func place(_ arguments: Arguments, _ isBefore: (Double, Double) -> Bool) throws -> Double {
        let numbers = try arguments.numbers(of: 0), number = try arguments.number(1)
        guard number > 0, number <= Double(numbers.count) else { throw CellError.number }
        return numbers.sorted(by: isBefore)[Int(number.rounded(.up)) - 1]
    }

    /// The one that comes first, when several are equally frequent.
    private static func mostFrequent(_ numbers: [Double]) throws -> Double {
        var counts: [Double: Int] = [:]
        for number in numbers { counts[number, default: 0] += 1 }
        let most = counts.values.max() ?? 0
        guard most > 1, let first = numbers.first(where: { counts[$0] == most }) else { throw CellError.missing }
        return first
    }

    // MARK: Money

    static func addMoney(to list: inout FunctionList) {
        list.addNumber("PMT", 3...5) { arguments in
            let (rate, count, now) = (try arguments.number(0), try arguments.number(1), try arguments.number(2))
            let later = try arguments.number(3, or: 0), isAtStart = try arguments.number(4, or: 0) != 0
            guard count != 0 else { throw CellError.number }
            guard rate != 0 else { return -(now + later) / count }
            let growth = pow(1 + rate, count)
            return -rate * (now * growth + later) / ((growth - 1) * (isAtStart ? 1 + rate : 1))
        }
        list.addNumber("FV", 3...5) { arguments in
            let (rate, count, payment) = (try arguments.number(0), try arguments.number(1), try arguments.number(2))
            let now = try arguments.number(3, or: 0), isAtStart = try arguments.number(4, or: 0) != 0
            guard rate != 0 else { return -(now + payment * count) }
            let growth = pow(1 + rate, count)
            return -(now * growth + payment * (isAtStart ? 1 + rate : 1) * (growth - 1) / rate)
        }
        list.addNumber("PV", 3...5) { arguments in
            let (rate, count, payment) = (try arguments.number(0), try arguments.number(1), try arguments.number(2))
            let later = try arguments.number(3, or: 0), isAtStart = try arguments.number(4, or: 0) != 0
            guard rate != 0 else { return -(later + payment * count) }
            let growth = pow(1 + rate, count)
            return -(later + payment * (isAtStart ? 1 + rate : 1) * (growth - 1) / rate) / growth
        }
        list.addNumber("NPER", 3...5) { arguments in
            let (rate, payment, now) = (try arguments.number(0), try arguments.number(1), try arguments.number(2))
            let later = try arguments.number(3, or: 0), isAtStart = try arguments.number(4, or: 0) != 0
            if rate == 0 {
                guard payment != 0 else { throw CellError.number }
                return -(now + later) / payment
            }
            let paid = payment * (isAtStart ? 1 + rate : 1) / rate
            return log((paid - later) / (now + paid)) / log(1 + rate)
        }
        list.addNumber("NPV", 2...most, firstRate) { arguments in
            let rate = try arguments.number(0)
            guard rate != -1 else { throw CellError.division }
            var sum = 0.0, growth = 1.0
            try arguments.forEachNumber(from: 1) {
                growth *= 1 + rate
                sum += $0 / growth
            }
            return sum
        }
        list.addNumber("IRR", 1...2, firstArea) { try innerRate($0.numbers(of: 0), $0.number(1, or: 0.1)) }
    }

    private static let firstRate: @Sendable (Int) -> Function.Kind = { $0 == 0 ? .one : .area }

    /// The rate at which everything together is worth nothing. Newton's way, as in Excel.
    private static func innerRate(_ payments: [Double], _ guess: Double) throws -> Double {
        guard payments.contains(where: { $0 > 0 }), payments.contains(where: { $0 < 0 }) else {
            throw CellError.number
        }
        var rate = guess
        for _ in 0..<100 {
            var value = 0.0, slope = 0.0
            for (year, payment) in payments.enumerated() {
                let growth = pow(1 + rate, Double(year))
                value += payment / growth
                slope -= Double(year) * payment / (growth * (1 + rate))
            }
            guard slope != 0, value.isFinite, slope.isFinite else { break }
            let next = rate - value / slope
            if abs(next - rate) < 1e-12 { return next }
            rate = next
        }
        throw CellError.number
    }
}
