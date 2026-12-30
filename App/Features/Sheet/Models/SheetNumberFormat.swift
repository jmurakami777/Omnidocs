import FormulaCore

/// The formats that somebody can choose from a menu.
struct SheetNumberFormat: Identifiable, Hashable {
    let title: String
    let code: String

    var id: String { code }

    private init(_ title: String, _ code: String) {
        self.title = title
        self.code = code
    }

    static let numbers = [
        SheetNumberFormat("General", "General"), SheetNumberFormat("Number", "#,##0.00"),
        SheetNumberFormat("Whole number", "#,##0"), SheetNumberFormat("Percent", "0.00%"),
        SheetNumberFormat("Fraction", "# ?/?"), SheetNumberFormat("Scientific", "0.00E+00"),
        SheetNumberFormat("Text", "@"),
    ]
    static let currencies = [
        SheetNumberFormat("Manat (TMT)", "#,##0.00\\ \"TMT\""), SheetNumberFormat("Won (₩)", "[$₩-412]#,##0"),
        SheetNumberFormat("Dollar ($)", "[$$-409]#,##0.00"), SheetNumberFormat("Euro (€)", "#,##0.00\\ [$€-1]"),
        SheetNumberFormat("Rouble (₽)", "#,##0.00\\ [$₽-419]"), SheetNumberFormat("Yuan (¥)", "[$¥-804]#,##0.00"),
    ]
    static let dates = [
        SheetNumberFormat("31.12.2026", "dd.mm.yyyy"), SheetNumberFormat("2026-12-31", "yyyy-mm-dd"),
        SheetNumberFormat("31 December 2026", "d mmmm yyyy"), SheetNumberFormat("Dec 26", "mmm yy"),
        SheetNumberFormat("14:30", "hh:mm"), SheetNumberFormat("31.12.2026 14:30", "dd.mm.yyyy hh:mm"),
        SheetNumberFormat("Hours over 24", "[h]:mm:ss"),
    ]

    /// Adds or takes away a digit behind the point, in every part of a format.
    /// - Returns: nil when the format has no digits.
    static func changed(_ code: String, decimals step: Int) -> String? {
        if NumberFormat(code).isGeneral { return step > 0 ? "0.0" : "0" }
        guard !NumberFormat(code).isTime, !code.contains("/") else { return nil }
        let parts = sections(code).map { changedPart($0, step) }
        return parts.contains { $0.hasDigits } ? parts.map(\.text).joined(separator: ";") : nil
    }

    /// Signs in quotation marks and brackets do not count.
    private static func sections(_ code: String) -> [String] {
        var parts = [""], isQuoted = false, isEscaped = false
        for sign in code {
            if sign == "\"", !isEscaped { isQuoted.toggle() }
            if sign == ";", !isQuoted, !isEscaped { parts.append("") } else { parts[parts.count - 1].append(sign) }
            isEscaped = sign == "\\" && !isEscaped
        }
        return parts
    }

    private static func changedPart(_ part: String, _ step: Int) -> (text: String, hasDigits: Bool) {
        var signs = Array(part), isQuoted = false, isBracket = false, last: Int?, point: Int?, end = 0
        var index = 0
        while index < signs.count {
            let sign = signs[index]
            if sign == "\\" || sign == "_" || sign == "*", !isQuoted {
                index += 2
                continue
            }
            if sign == "\"" { isQuoted.toggle() }
            if sign == "[", !isQuoted { isBracket = true }
            if !isQuoted, !isBracket {
                if sign == "E" || sign == "e" { break }
                if sign == ".", point == nil { point = index }
                if "0#?".contains(sign) { (last, end) = (index, index) }
            }
            if sign == "]" { isBracket = false }
            index += 1
        }
        guard let last else { return (part, false) }
        let digits = point.map { last > $0 ? last - $0 : 0 } ?? 0, wanted = min(max(digits + step, 0), 15)
        if let point, wanted == 0 {
            signs.removeSubrange(point...max(point, last))
        } else if point != nil {
            if wanted > digits { signs.insert("0", at: end + 1) } else if wanted < digits { signs.remove(at: end) }
        } else if wanted > 0 {
            signs.insert(contentsOf: [".", "0"], at: last + 1)
        }
        return (String(signs), true)
    }
}
