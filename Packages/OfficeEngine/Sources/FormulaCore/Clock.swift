import Foundation

/// One moment, ready to be written.
struct Clock {
    let day: Int
    /// All seconds since day 0.
    let seconds: Int
    /// Tenths, hundredths or thousandths of a second.
    let part: Int
    let digits: Int
    /// The clock has 12 hours.
    let hasHalf: Bool
    let names: DateNames

    func text(_ time: NumberFormat.TimePart) -> String {
        let hour = seconds / 3_600 % 24
        switch time {
        case .hour(let count): return padded(hasHalf ? (hour + 11) % 12 + 1 : hour, count)
        case .minute(let count): return padded(seconds / 60 % 60, count)
        case .second(let count): return padded(seconds % 60, count)
        case .fraction(let count):
            let digits = padded(part, digits, most: 3)
            return "." + digits.prefix(count) + String(repeating: "0", count: max(0, count - digits.count))
        case .allHours(let count): return padded(seconds / 3_600, count, most: count)
        case .allMinutes(let count): return padded(seconds / 60, count, most: count)
        case .allSeconds(let count): return padded(seconds, count, most: count)
        case .half(let isShort): return isShort ? (hour < 12 ? "A" : "P") : hour < 12 ? "AM" : "PM"
        case .year, .month, .day: return date(time)
        }
    }

    private func date(_ time: NumberFormat.TimePart) -> String {
        let date = DateParts(day: day)
        switch time {
        case .year(let count): return count < 3 ? padded(date.year % 100, 2) : padded(date.year, 4, most: 4)
        case .month(let count):
            switch count {
            case 1, 2: return padded(date.month, count)
            case 3: return names.shortMonths[date.month - 1]
            case 5: return String(names.months[date.month - 1].prefix(1))
            default: return names.months[date.month - 1]
            }
        case .day(let count):
            if count < 3 { return padded(date.day, count) }
            // The names begin with Sunday, the numbers with Saturday.
            let weekday = (DateParts.weekday(day) + 6) % 7
            return count == 3 ? names.shortDays[weekday] : names.days[weekday]
        default: return ""
        }
    }

    private func padded(_ number: Int, _ count: Int, most: Int = 2) -> String {
        let text = String(number)
        return String(repeating: "0", count: max(0, min(count, most) - text.count)) + text
    }
}

/// The names of months and days.
struct DateNames: Sendable {
    let months, shortMonths, days, shortDays: [String]

    private static let english = DateNames(
        months: [
            "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
            "November", "December",
        ],
        shortMonths: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"],
        days: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"],
        shortDays: ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    )

    /// The languages that people here work with, by the lower part of Microsoft's number.
    private static let languages = [
        0x04: "zh", 0x07: "de", 0x0A: "es", 0x0C: "fr", 0x10: "it", 0x11: "ja", 0x12: "ko", 0x19: "ru", 0x1F: "tr",
        0x22: "uk", 0x3F: "kk", 0x42: "tk", 0x43: "uz",
    ]
    private static let known = languages.mapValues { name in
        (standalone: DateNames(name, isStandalone: true), inDates: DateNames(name, isStandalone: false))
    }

    init(_ language: Int?) {
        guard let language, let names = Self.known[language & 0x3FF] else {
            self = Self.english
            return
        }
        // Numbers from 0xF000 on ask for the form that stands next to a day, such as "января".
        self = language >= 0xF000 ? names.inDates : names.standalone
    }

    private init(_ language: String, isStandalone: Bool) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: language)
        months = isStandalone ? calendar.standaloneMonthSymbols : calendar.monthSymbols
        shortMonths = isStandalone ? calendar.shortStandaloneMonthSymbols : calendar.shortMonthSymbols
        days = calendar.standaloneWeekdaySymbols
        shortDays = calendar.shortStandaloneWeekdaySymbols
    }

    private init(months: [String], shortMonths: [String], days: [String], shortDays: [String]) {
        self.months = months
        self.shortMonths = shortMonths
        self.days = days
        self.shortDays = shortDays
    }
}
