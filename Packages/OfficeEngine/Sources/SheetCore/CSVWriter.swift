import Foundation

/// Writes a table as text with one line for each row.
public struct CSVWriter: Sendable {
    public enum Separator: String, CaseIterable, Sendable {
        case comma = ",", semicolon = ";", tab = "\t"
    }

    public var separator: Separator
    /// The answers of other people can begin like a formula. Excel would calculate it, and some formulas send data
    /// away.
    public var guardsAgainstFormulas: Bool
    private let clock: Date.VerbatimFormatStyle

    public init(separator: Separator = .comma, guardsAgainstFormulas: Bool = false, zone: TimeZone = .current) {
        self.separator = separator
        self.guardsAgainstFormulas = guardsAgainstFormulas
        clock = Date.VerbatimFormatStyle(
            format: """
            \(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \
            \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)
            """,
            locale: Locale(identifier: "en_US_POSIX"), timeZone: zone, calendar: Calendar(identifier: .gregorian)
        )
    }

    /// In UTF-8, with the sign at the beginning that Excel needs to recognise it.
    public func data(_ table: DataTable) -> Data {
        let rows = [table.columns.map { TableValue.text($0.title) }] + table.rows
        return Data([0xEF, 0xBB, 0xBF]) + Data(rows.map(line).joined().utf8)
    }

    private func line(_ row: [TableValue]) -> String {
        row.map(field).joined(separator: separator.rawValue) + "\r\n"
    }

    private func field(_ value: TableValue) -> String {
        switch value {
        case .empty: ""
        case .number(let number): Self.text(of: number)
        case .date(let date): quoted(date.formatted(clock))
        case .text(let text): quoted(guardsAgainstFormulas && Self.looksLikeFormula(text) ? "'" + text : text)
        }
    }

    /// Without the ".0" of whole numbers.
    static func text(of number: Double) -> String {
        guard number.isFinite else { return "" }
        return number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
    }

    private func quoted(_ text: String) -> String {
        let needsQuotes = text.unicodeScalars.contains { ["\"", "\r", "\n", ",", ";", "\t"].contains($0) }
            || text.first == " " || text.last == " "
        return needsQuotes ? "\"" + text.replacing("\"", with: "\"\"") + "\"" : text
    }

    /// Numbers are none, also with spaces and brackets as in a telephone number.
    static func looksLikeFormula(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first else { return false }
        if ["=", "@", "\t", "\r"].contains(first) { return true }
        guard ["+", "-"].contains(first) else { return false }
        let harmless = Set("0123456789 ().,".unicodeScalars)
        return !text.unicodeScalars.dropFirst().allSatisfy(harmless.contains)
    }
}
