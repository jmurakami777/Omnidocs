import Foundation

extension FunctionList {
    static func addDates(to list: inout FunctionList) {
        list.addNumber("TODAY", 0...0) { $0.context.now.rounded(.down) }
        list.addNumber("NOW", 0...0) { $0.context.now }
        list.addNumber("DATE", 3...3) { arguments in
            var year = try arguments.whole(0)
            guard (0..<10_000).contains(year) else { throw CellError.number }
            if year < 1900 { year += 1900 }
            let serial = DateParts.serial(year: year, month: try arguments.whole(1), day: try arguments.whole(2))
            return try valid(serial, arguments.context)
        }
        list.addNumber("TIME", 3...3) { arguments in
            let hours = try arguments.whole(0), minutes = try arguments.whole(1), seconds = try arguments.whole(2)
            guard max(abs(hours), abs(minutes), abs(seconds)) <= 32_767 else { throw CellError.number }
            let all = Double(hours * 3_600 + minutes * 60 + seconds) / 86_400
            guard all >= 0 else { throw CellError.number }
            return all - all.rounded(.down)
        }
        list.addNumber("YEAR", 1...1) { Double(try $0.date(0).year) }
        list.addNumber("MONTH", 1...1) { Double(try $0.date(0).month) }
        list.addNumber("DAY", 1...1) { Double(try $0.date(0).day) }
        list.addNumber("HOUR", 1...1) { Double(try $0.date(0).hour) }
        list.addNumber("MINUTE", 1...1) { Double(try $0.date(0).minute) }
        list.addNumber("SECOND", 1...1) { Double(try $0.date(0).second) }
        list.addNumber("DATEVALUE", 1...1) { arguments in
            let number = NumberText.read(try arguments.text(0))?.number
            guard let number, number >= 1 else { throw CellError.value }
            return try valid(Int(number), arguments.context)
        }
        list.addNumber("TIMEVALUE", 1...1) { arguments in
            guard let number = NumberText.read(try arguments.text(0))?.number else { throw CellError.value }
            return number - number.rounded(.down)
        }
        addWeeks(to: &list)
        addMonths(to: &list)
        addDistances(to: &list)
        addWorkdays(to: &list)
    }

    /// Files that count from 1904 have smaller numbers for the same day.
    fileprivate static func valid(_ serial: Int?, _ context: CalculationContext) throws -> Double {
        guard let serial, (0...DateParts.lastSerial).contains(serial) else { throw CellError.number }
        let shifted = serial - (context.date1904 ? DateParts.shift1904 : 0)
        guard shifted >= 0 else { throw CellError.number }
        return Double(shifted)
    }

    // MARK: Weeks

    private static func addWeeks(to list: inout FunctionList) {
        list.addNumber("WEEKDAY", 1...2) { arguments in
            let day = try arguments.day(0), type = try arguments.whole(1, or: 1)
            // From Monday, which is 0.
            let weekday = (DateParts.weekday(day) + 5) % 7
            switch type {
            case 1: return Double((weekday + 1) % 7 + 1)
            case 2: return Double(weekday + 1)
            case 3: return Double(weekday)
            case 11...17: return Double((weekday + 18 - type) % 7 + 1)
            default: throw CellError.number
            }
        }
        list.addNumber("WEEKNUM", 1...2) { arguments in
            let day = try arguments.day(0), type = try arguments.whole(1, or: 1)
            if type == 21 { return isoWeek(day) }
            let start: Int = switch type {
            case 1, 17: 6
            case 2, 11: 0
            case 12...16: type - 11
            default: throw CellError.number
            }
            guard let first = DateParts.serial(year: DateParts(day: day).year, month: 1, day: 1) else {
                throw CellError.number
            }
            let offset = (DateParts.weekday(first) + 5 - start + 7) % 7
            return Double((day - first + offset) / 7 + 1)
        }
        list.addNumber("ISOWEEKNUM", 1...1) { isoWeek(try $0.day(0)) }
    }

    /// The week belongs to the year of its Thursday.
    private static func isoWeek(_ day: Int) -> Double {
        let thursday = day + 3 - (DateParts.weekday(day) + 5) % 7
        let first = DateParts.serial(year: DateParts(day: max(0, thursday)).year, month: 1, day: 1) ?? 1
        return Double((thursday - first) / 7 + 1)
    }

    // MARK: Months

    private static func addMonths(to list: inout FunctionList) {
        list.addNumber("EDATE", 2...2) { arguments in
            let date = try arguments.date(0), months = try arguments.whole(1)
            return try valid(serial(date, adding: months), arguments.context)
        }
        list.addNumber("EOMONTH", 2...2) { arguments in
            let date = try arguments.date(0), months = try arguments.whole(1)
            let serial = DateParts.serial(year: date.year, month: date.month + months + 1, day: 0)
            return try valid(serial, arguments.context)
        }
    }

    /// The 31st becomes the last day of a shorter month.
    private static func serial(_ date: DateParts, adding months: Int) -> Int? {
        guard abs(months) < 200_000 else { return nil }
        let all = date.year * 12 + date.month - 1 + months
        guard all >= 1900 * 12 else { return nil }
        let year = all / 12, month = all % 12 + 1
        let day = min(date.day, DateParts.length(ofMonth: month, in: year))
        return DateParts.serial(year: year, month: month, day: day)
    }

    // MARK: From one day to another

    private static func addDistances(to list: inout FunctionList) {
        list.addNumber("DAYS", 2...2) { Double(try $0.day(0) - $0.day(1)) }
        list.addNumber("DAYS360", 2...3) { arguments in
            Double(days360(try arguments.date(0), try arguments.date(1), isEuropean: try arguments.bool(2)))
        }
        list.addNumber("DATEDIF", 3...3) { arguments in
            let start = try arguments.day(0), end = try arguments.day(1)
            guard start <= end else { throw CellError.number }
            return Double(try distance(start, end, try arguments.text(2).lowercased()))
        }
        list.addNumber("YEARFRAC", 2...3) { arguments in
            let days = [try arguments.day(0), try arguments.day(1)].sorted()
            let start = DateParts(day: days[0]), end = DateParts(day: days[1]), count = Double(days[1] - days[0])
            switch try arguments.whole(2) {
            case 0: return Double(days360(start, end, isEuropean: false)) / 360
            case 1: return count / yearLength(start, end, days)
            case 2: return count / 360
            case 3: return count / 365
            case 4: return Double(days360(start, end, isEuropean: true)) / 360
            default: throw CellError.number
            }
        }
    }

    private static func distance(_ first: Int, _ last: Int, _ unit: String) throws -> Int {
        let start = DateParts(day: first), end = DateParts(day: last)
        let months = (end.year - start.year) * 12 + end.month - start.month - (end.day < start.day ? 1 : 0)
        switch unit {
        case "d": return last - first
        case "m": return months
        case "y": return months / 12
        case "ym": return months % 12
        case "md":
            if end.day >= start.day { return end.day - start.day }
            // From the same day of the month before.
            let before = DateParts.serial(year: end.year, month: end.month - 1, day: start.day) ?? last
            return last - before
        case "yd":
            let year = (end.month, end.day) < (start.month, start.day) ? end.year - 1 : end.year
            return last - (DateParts.serial(year: year, month: start.month, day: start.day) ?? last)
        default: throw CellError.number
        }
    }

    private static func days360(_ start: DateParts, _ end: DateParts, isEuropean: Bool) -> Int {
        var first = start.day, last = end.day
        let isEndOfFebruary = start.month == 2 && first == DateParts.length(ofMonth: 2, in: start.year)
        if first == 31 || !isEuropean && isEndOfFebruary { first = 30 }
        if last == 31, isEuropean || first == 30 { last = 30 }
        return (end.year - start.year) * 360 + (end.month - start.month) * 30 + last - first
    }

    private static func yearLength(_ start: DateParts, _ end: DateParts, _ days: [Int]) -> Double {
        let isWithinOneYear = end.year == start.year
            || end.year == start.year + 1 && (end.month, end.day) <= (start.month, start.day)
        guard isWithinOneYear else {
            let lengths = (start.year...end.year).map { DateParts.isLeap($0) ? 366.0 : 365 }
            return lengths.reduce(0, +) / Double(lengths.count)
        }
        if start.year == end.year { return DateParts.isLeap(start.year) ? 366 : 365 }
        let hasLeapDay = [start.year, end.year].contains { year in
            let day = DateParts.isLeap(year) ? DateParts.serial(year: year, month: 2, day: 29) : nil
            return day.map { (days[0]...days[1]).contains($0) } ?? false
        }
        return hasLeapDay ? 366 : 365
    }

    // MARK: Workdays

    private static func addWorkdays(to list: inout FunctionList) {
        list.addNumber("NETWORKDAYS", 2...3, { $0 == 2 ? .area : .one }) { arguments in
            let days = [try arguments.day(0), try arguments.day(1)], first = min(days[0], days[1])
            let last = max(days[0], days[1]), free = try freeDays(arguments)
            let count = workdays(before: last + 1) - workdays(before: first)
                - free.count { (first...last).contains($0) }
            return Double(days[0] <= days[1] ? count : -count)
        }
        list.addNumber("WORKDAY", 2...3, { $0 == 2 ? .area : .one }) { arguments in
            var day = try arguments.day(0), rest = try arguments.whole(1)
            let free = try freeDays(arguments), step = rest < 0 ? -1 : 1
            // Whole weeks first, so that a large number does not take long.
            if free.isEmpty, abs(rest) > 10 {
                let weeks = abs(rest) / 5 - 1
                day += step * weeks * 7
                rest -= step * weeks * 5
            }
            while rest != 0 {
                day += step
                guard (0...DateParts.lastSerial).contains(day) else { throw CellError.number }
                if DateParts.weekday(day) > 1, !free.contains(day) { rest -= step }
            }
            return try valid(day, arguments.context)
        }
    }

    /// Only those that would be workdays.
    private static func freeDays(_ arguments: Arguments) throws -> Set<Int> {
        guard arguments.has(2) else { return [] }
        let shift = arguments.context.date1904 ? DateParts.shift1904 : 0
        let numbers = try arguments.numbers(of: 2).filter { abs($0) < 1e9 }
        return Set(numbers.map { Int($0) + shift }.filter { DateParts.weekday($0) > 1 })
    }

    /// From the first Saturday on, which was day 0.
    private static func workdays(before day: Int) -> Int { day / 7 * 5 + max(0, day % 7 - 2) }
}

extension Arguments {
    fileprivate func serial(_ index: Int) throws -> Double {
        let number = try number(index), serial = number + Double(context.date1904 ? DateParts.shift1904 : 0)
        guard serial >= 0, serial < Double(DateParts.lastSerial + 1) else { throw CellError.number }
        return serial
    }

    fileprivate func day(_ index: Int) throws -> Int { Int(try serial(index)) }

    fileprivate func date(_ index: Int) throws -> DateParts {
        guard let parts = DateParts(serial: try serial(index)) else { throw CellError.number }
        return parts
    }
}
