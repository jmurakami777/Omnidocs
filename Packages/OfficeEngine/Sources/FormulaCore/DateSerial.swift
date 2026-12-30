import Foundation

/// Excel counts days. 1 is 1 January 1900, and 60 is 29 February 1900, a day that never was.
public struct DateParts: Equatable, Sendable {
    public var year, month, day: Int
    public var hour = 0, minute = 0, second = 0

    public static let lastSerial = 2_958_465

    /// Files from old Macs count from 1904.
    public static let shift1904 = 1_462

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// Nil before 1900 and after 9999.
    public init?(serial: Double) {
        guard serial >= 0, serial < Double(Self.lastSerial + 1) else { return nil }
        self.init(day: Int(serial))
        let seconds = Int(((serial - serial.rounded(.down)) * 86_400).rounded()) % 86_400
        (hour, minute, second) = (seconds / 3_600, seconds / 60 % 60, seconds % 60)
    }

    init(day serial: Int) {
        switch serial {
        case 0: self.init(year: 1900, month: 1, day: 0)
        case 60: self.init(year: 1900, month: 2, day: 29)
        default:
            // Days since 1 March of the year 0, in groups of 400 years.
            let days = serial + (serial < 60 ? 1 : 0) + 693_899
            let era = days / 146_097, dayOfEra = days % 146_097
            let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
            let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
            let month = (5 * dayOfYear + 2) / 153
            self.init(
                year: yearOfEra + era * 400 + (month >= 10 ? 1 : 0), month: month < 10 ? month + 3 : month - 9,
                day: dayOfYear - (153 * month + 2) / 5 + 1
            )
        }
    }

    /// Months and days can be too large or too small, and then count into other years.
    static func serial(year: Int, month: Int, day: Int) -> Int? {
        guard abs(year) < 100_000, abs(month) < 1_000_000, abs(day) < 10_000_000 else { return nil }
        let months = year * 12 + month - 1
        let first = firstDay(year: Int((Double(months) / 12).rounded(.down)), month: ((months % 12) + 12) % 12 + 1)
        return first + day - 1
    }

    private static func firstDay(year: Int, month: Int) -> Int {
        let shifted = month <= 2 ? year - 1 : year
        let era = Int((Double(shifted) / 400).rounded(.down)), yearOfEra = shifted - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5
        let days = era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 693_899
        // The 29 February that never was moves everything before March 1900.
        return days <= 60 ? days - 1 : days
    }

    static func length(ofMonth month: Int, in year: Int) -> Int {
        switch month {
        case 2: isLeap(year) || year == 1900 ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    static func isLeap(_ year: Int) -> Bool {
        year.isMultiple(of: 4) && !year.isMultiple(of: 100) || year.isMultiple(of: 400)
    }

    /// 0 is Saturday, as Excel sees it: also before March 1900.
    static func weekday(_ serial: Int) -> Int { serial % 7 }

    /// The number of a moment on the clock of the user.
    public static func serial(_ date: Date, in zone: TimeZone) -> Double {
        (date.timeIntervalSince1970 + Double(zone.secondsFromGMT(for: date))) / 86_400 + 25_569
    }

    public static func date(_ serial: Double, in zone: TimeZone) -> Date {
        let seconds = (serial - 25_569) * 86_400, guess = Date(timeIntervalSince1970: seconds)
        let first = guess.addingTimeInterval(-Double(zone.secondsFromGMT(for: guess)))
        return guess.addingTimeInterval(-Double(zone.secondsFromGMT(for: first)))
    }
}

/// Dates and times that people type.
enum DateText {
    private static let months = [
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october",
        "november", "december",
    ]

    static func read(_ text: String) -> NumberText.Reading? {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        if let time = time(text) { return NumberText.Reading(number: time.number, format: time.format) }
        if let date = date(text) { return NumberText.Reading(number: Double(date.serial), format: date.format) }
        // First the date, then the time, which can have an AM or PM.
        for count in [1, 2] where parts.count > count {
            let day = parts.dropLast(count).joined(separator: " "), clock = parts.suffix(count).joined(separator: " ")
            guard let date = date(day), let time = time(clock) else { continue }
            return NumberText.Reading(number: Double(date.serial) + time.number, format: "yyyy-mm-dd h:mm")
        }
        return nil
    }

    private static func time(_ text: String) -> (number: Double, format: String)? {
        let shape = /([0-9]{1,4}):([0-9]{1,2})(?::([0-9]{1,2})(\.[0-9]{1,3})?)?(?: ?([AaPp])[Mm]?)?/
        guard let match = text.wholeMatch(of: shape) else { return nil }
        guard var hour = Int(match.1), let minute = Int(match.2), minute < 60 else { return nil }
        let second = match.3.flatMap { Int($0) } ?? 0, part = match.4.flatMap { Double("0" + $0) } ?? 0
        guard second < 60 else { return nil }
        if let half = match.5 {
            guard (1...12).contains(hour) else { return nil }
            hour = hour % 12 + (half.lowercased() == "p" ? 12 : 0)
        }
        let number = (Double(hour * 3_600 + minute * 60 + second) + part) / 86_400
        let end = match.5 == nil ? "" : " AM/PM"
        return (number, (hour > 23 ? "[h]:mm:ss" : match.3 == nil ? "h:mm" : "h:mm:ss") + end)
    }

    private static func date(_ text: String) -> (serial: Int, format: String)? {
        if let match = text.wholeMatch(of: /([0-9]{4})([-\/.])([0-9]{1,2})[-\/.]([0-9]{1,2})\.?/) {
            return serial(match.1, match.3, match.4).map { ($0, "yyyy-mm-dd") }
        }
        // As in Turkmenistan, Russia and most of the world: the day first.
        if let match = text.wholeMatch(of: /([0-9]{1,2})([.\/-])([0-9]{1,2})[.\/-]([0-9]{4}|[0-9]{2})/) {
            return serial(match.4, match.3, match.1).map { ($0, match.2 == "." ? "dd.mm.yyyy" : "dd/mm/yyyy") }
        }
        if let match = text.wholeMatch(of: /([0-9]{1,2})[- ]([A-Za-z]{3,9})\.?[-, ]+([0-9]{4}|[0-9]{2})/) {
            return month(match.2).flatMap { serial(match.3, "\($0)", match.1) }.map { ($0, "d-mmm-yy") }
        }
        if let match = text.wholeMatch(of: /([A-Za-z]{3,9})\.? ([0-9]{1,2}),? ([0-9]{4})/) {
            return month(match.1).flatMap { serial(match.3, "\($0)", match.2) }.map { ($0, "d-mmm-yy") }
        }
        return nil
    }

    private static func month(_ name: Substring) -> Int? {
        let name = name.lowercased()
        return months.firstIndex { $0 == name || $0.prefix(3) == name }.map { $0 + 1 }
    }

    private static func serial(_ year: Substring, _ month: Substring, _ day: Substring) -> Int? {
        guard var year = Int(year), let month = Int(month), let day = Int(day) else { return nil }
        // Excel puts 29 into this century and 30 into the last one.
        if year < 100 { year += year < 30 ? 2000 : 1900 }
        guard (1900...9999).contains(year), (1...12).contains(month) else { return nil }
        guard (1...DateParts.length(ofMonth: month, in: year)).contains(day) else { return nil }
        return DateParts.serial(year: year, month: month, day: day)
    }
}
