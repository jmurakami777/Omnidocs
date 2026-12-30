import Foundation

/// Numbers as Excel writes and reads them, with a point and commas.
public enum NumberText {
    private static let powers = (0...22).map { pow(10, Double($0)) }

    /// Exact for all powers that a number can hold without rounding.
    static func power(_ exponent: Int) -> Double {
        powers.indices.contains(exponent) ? powers[exponent] : pow(10, Double(exponent))
    }

    /// The digits of a number, without the point, and where the point stands: 0 for "0.digits".
    static func digits(_ number: Double, count: Int) -> (digits: [UInt8], point: Int) {
        guard number != 0, number.isFinite else { return ([48], 1) }
        let text = String(format: "%.\(max(0, count - 1))e", abs(number))
        guard let mark = text.lastIndex(of: "e") else { return ([48], 1) }
        var digits = text[..<mark].utf8.filter { $0 != 46 }
        while digits.count > 1, digits.last == 48 { digits.removeLast() }
        return (digits, (Int(text[text.index(after: mark)...]) ?? 0) + 1)
    }

    /// The format "General", where there is room enough.
    public static func general(_ number: Double) -> String { general(number, digits: 15, longest: 21) }

    /// - Parameter longest: with more signs than this it becomes something like 1E+20.
    static func general(_ number: Double, digits most: Int, longest: Int) -> String {
        guard number != 0 else { return "0" }
        guard number.isFinite else { return CellError.number.rawValue }
        let (digits, point) = digits(number, count: most), sign = number < 0 ? "-" : ""
        let isLong = point > longest - 1 || point <= 0 && digits.count - point + 2 > longest
        if isLong {
            let rest = digits.dropFirst()
            let exponent = point - 1, size = abs(exponent)
            return sign + String(decoding: digits.prefix(1), as: UTF8.self)
                + (rest.isEmpty ? "" : "." + String(decoding: rest, as: UTF8.self))
                + (exponent < 0 ? "E-" : "E+") + (size < 10 ? "0" : "") + String(size)
        }
        if point <= 0 {
            return sign + "0." + String(repeating: "0", count: -point) + String(decoding: digits, as: UTF8.self)
        }
        if digits.count <= point {
            return sign + String(decoding: digits, as: UTF8.self) + String(repeating: "0", count: point - digits.count)
        }
        return sign + String(decoding: digits[..<point], as: UTF8.self) + "."
            + String(decoding: digits[point...], as: UTF8.self)
    }

    /// A number in a formula. Excel forgets everything after 15 digits.
    static func literal(_ text: some StringProtocol) -> Double? {
        let bytes = Array(text.utf8)
        guard bytes.count > 15 else { return Double(text) }
        var kept: [UInt8] = [], count = 0, isExponent = false
        for byte in bytes {
            if byte == 69 || byte == 101 { isExponent = true }
            guard !isExponent, (48...57).contains(byte) else {
                kept.append(byte)
                continue
            }
            if count > 0 || byte != 48 { count += 1 }
            kept.append(count > 15 ? 48 : byte)
        }
        return Double(String(decoding: kept, as: UTF8.self))
    }

    // MARK: Reading

    /// What a text means when a formula needs a number, or somebody types it into a cell.
    public struct Reading: Equatable, Sendable {
        public let number: Double
        /// How the cell shows it from now on. Nil: as before.
        public let format: String?
    }

    public static func read(_ text: String) -> Reading? {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard let first = text.unicodeScalars.first, text.utf8.count < 64 else { return nil }
        // Most texts are no numbers.
        let isSign = "+-.($€£¥₩₽₺".unicodeScalars.contains(first)
        guard ("0"..."9").contains(first) || isSign || first.properties.isAlphabetic else { return nil }
        return plain(text) ?? fraction(text) ?? DateText.read(text)
    }

    private static let currencies: [Character: String] = [
        "$": "$#,##0.00", "€": "[$€-2] #,##0.00", "£": "[$£-809]#,##0.00", "¥": "[$¥-411]#,##0", "₩": "[$₩-412]#,##0",
        "₽": "#,##0.00 [$₽-419]", "₺": "[$₺-41F]#,##0.00",
    ]

    private static func plain(_ text: String) -> Reading? {
        var rest = Substring(text), isNegative = false, format: String?, isPercent = false, isCurrency = false
        if rest.first == "(", rest.last == ")" {
            isNegative = true
            rest = rest.dropFirst().dropLast()
        }
        func skipSpace() { rest = rest.drop { $0 == " " } }
        for _ in 0..<2 {
            if let sign = rest.first, sign == "-" || sign == "+", !isNegative {
                isNegative = sign == "-"
                rest = rest.dropFirst()
                skipSpace()
            }
            if let sign = rest.first, let known = currencies[sign], !isCurrency {
                (format, isCurrency) = (known, true)
                rest = rest.dropFirst()
                skipSpace()
            }
        }
        if let sign = rest.last, let known = currencies[sign], !isCurrency {
            (format, isCurrency) = (known, true)
            rest = rest.dropLast()
        } else if rest.last == "%", !isCurrency {
            isPercent = true
            rest = rest.dropLast()
        }
        while rest.last == " " { rest = rest.dropLast() }
        guard let (number, hasGroups, decimals) = grouped(rest) else { return nil }
        if isPercent { format = decimals > 0 ? "0.00%" : "0%" }
        if hasGroups, format == nil { format = decimals > 0 ? "#,##0.00" : "#,##0" }
        if rest.utf8.contains(where: { $0 == 69 || $0 == 101 }), format == nil { format = "0.00E+00" }
        return Reading(number: (isNegative ? -number : number) / (isPercent ? 100 : 1), format: format)
    }

    /// Digits with commas at the right places, a point and an exponent.
    private static func grouped(_ text: Substring) -> (number: Double, hasGroups: Bool, decimals: Int)? {
        let parts = text.split(separator: ".", maxSplits: 1, omittingEmptySubsequences: false)
        let groups = parts[0].split(separator: ",", omittingEmptySubsequences: false)
        let isGrouped = groups.count > 1
        func areDigits(_ text: Substring) -> Bool { text.utf8.allSatisfy { (48...57).contains($0) } }
        if isGrouped {
            guard groups[0].utf8.count > 0, groups.dropLast().allSatisfy(areDigits) else { return nil }
            guard groups.dropFirst().dropLast().allSatisfy({ $0.utf8.count == 3 }) else { return nil }
            guard let last = groups.last, last.utf8.prefix(3).count == 3, areDigits(last.prefix(3)) else { return nil }
        }
        let plain = isGrouped ? Substring(text.replacing(",", with: "")) : text
        guard let first = plain.utf8.first, (48...57).contains(first) || first == 46, plain != "." else { return nil }
        let signs: Set<UInt8> = [43, 45, 46, 69, 101]
        guard plain.utf8.allSatisfy({ (48...57).contains($0) || signs.contains($0) }) else { return nil }
        guard let number = literal(plain), number.isFinite else { return nil }
        return (number, isGrouped, parts.count > 1 ? parts[1].utf8.prefix { (48...57).contains($0) }.count : 0)
    }

    /// Such as "1 1/2". Without a whole number in front it is a date.
    private static func fraction(_ text: String) -> Reading? {
        guard let match = text.wholeMatch(of: /(-?)([0-9]{1,9}) +([0-9]{1,5})\/([0-9]{1,5})/) else { return nil }
        guard let whole = Double(match.2), let top = Double(match.3), let bottom = Double(match.4) else { return nil }
        guard bottom != 0 else { return nil }
        let number = whole + top / bottom
        return Reading(number: match.1.isEmpty ? number : -number, format: bottom < 10 ? "# ?/?" : "# ??/??")
    }
}

extension Double {
    /// With the 15 digits that Excel uses for its decisions.
    var rounded15: Double {
        guard self != 0, isFinite else { return self }
        return Double(String(format: "%.14e", self)) ?? self
    }
}
