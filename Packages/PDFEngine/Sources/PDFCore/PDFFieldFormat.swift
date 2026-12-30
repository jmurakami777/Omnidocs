import Foundation

/// How a form writes a date. The letters are those of Acrobat: d, m and y; H, M and s for the time.
public struct PDFDateFormat: Hashable, Sendable {
    public let pattern: String

    public init(_ pattern: String) {
        self.pattern = pattern
    }

    public func text(for date: Date) -> String { formatter.string(from: date) }

    public func date(from text: String) -> Date? {
        formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }

    public var example: String { text(for: Date(timeIntervalSince1970: 1_798_588_800)) }

    private var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = false
        formatter.dateFormat = foundationPattern
        return formatter
    }

    /// In a date, Acrobat writes "m" for the month and "M" for the minute. Foundation wants the opposite.
    private var foundationPattern: String {
        String(pattern.map { letter in
            switch letter {
            case "m": "M"
            case "M": "m"
            default: letter
            }
        }).replacing("tt", with: "a")
    }
}

/// How a form writes a number.
public struct PDFNumberFormat: Hashable, Sendable {
    public let decimals: Int
    /// Between the thousands. Can be empty.
    public let separator: String
    public let point: String
    public let currency: String
    public let isCurrencyFirst: Bool

    public init(
        decimals: Int, separator: String = "", point: String = ".", currency: String = "", isCurrencyFirst: Bool = false
    ) {
        self.decimals = min(max(decimals, 0), 10)
        self.separator = separator
        self.point = point
        self.currency = currency
        self.isCurrencyFirst = isCurrencyFirst
    }

    public func text(for number: Double) -> String {
        let digits = String(format: "%.\(decimals)f", abs(number)).split(separator: ".")
        let whole = String((digits.first ?? "0").reversed().enumerated().reduce(into: "") { text, next in
            if next.offset > 0, next.offset % 3 == 0 { text += String(separator.reversed()) }
            text.append(next.element)
        }.reversed())
        let isZero = digits.allSatisfy { $0.allSatisfy { $0 == "0" } }
        let text = (number < 0 && !isZero ? "-" : "") + whole + (digits.count > 1 ? point + digits[1] : "")
        return isCurrencyFirst ? currency + text : text + currency
    }

    /// With a decimal comma or a decimal point, and with spaces between the thousands.
    public static func number(from text: String) -> Double? {
        let compact = text.filter { !$0.isWhitespace && $0 != "\u{A0}" && $0 != "\u{202F}" }
        if let number = Double(compact.replacing(",", with: ".")), number.isFinite { return number }
        // 1,234.5 and 1.234,5
        guard let last = compact.lastIndex(where: { $0 == "," || $0 == "." }) else { return nil }
        let whole = compact[..<last].filter { $0 != "," && $0 != "." }
        return Double(whole + "." + compact[compact.index(after: last)...]).flatMap { $0.isFinite ? $0 : nil }
    }
}
