/// Writes one value the way one section of a format says.
struct SectionWriter {
    private let section: NumberFormat.Section
    private var look: NumberFormat.Look

    init(_ section: NumberFormat.Section) {
        self.section = section
        look = NumberFormat.Look("", color: section.color)
    }

    func text(_ text: String) -> NumberFormat.Look {
        var writer = self
        for part in section.parts {
            if part == .text { writer.look.text += text } else { writer.addPlain(part) }
        }
        return writer.look
    }

    func number(_ number: Double) -> NumberFormat.Look {
        var writer = self
        let hasValue: Bool
        if section.parts.contains(.slash) {
            hasValue = writer.addFraction(abs(number))
        } else if case .exponent = section.parts.first(where: { if case .exponent = $0 { true } else { false } }) {
            hasValue = writer.addExponent(abs(number))
        } else {
            hasValue = writer.addDecimal(abs(number))
        }
        if number < 0, hasValue {
            writer.look.text = "-" + writer.look.text
            if let fill = writer.look.fill { writer.look.fill = (fill.place + 1, fill.sign) }
        }
        return writer.look
    }

    /// Everything that does not depend on the value.
    private mutating func addPlain(_ part: NumberFormat.Part) {
        switch part {
        case .literal(let text): look.text += text
        case .space: look.text += " "
        case .fill(let sign): look.fill = (look.text.count, sign)
        case .percent: look.text += "%"
        default: break
        }
    }

    // MARK: Numbers

    /// - Returns: whether anything but zeros is shown.
    private mutating func addDecimal(_ number: Double) -> Bool {
        let percents = section.parts.count { $0 == .percent }
        let places = DigitPlaces(section.parts)
        let shown = ShownDigits(number, shift: percents * 2 - section.thousands * 3, decimals: places.decimals.count)
        add(shown, places)
        guard places.count > 0 else { return true }
        return !shown.isZero
    }

    private mutating func addExponent(_ number: Double) -> Bool {
        let places = DigitPlaces(section.parts), group = places.whole.count
        var exponent = 0
        if number != 0 {
            let point = NumberText.digits(number, count: 15).point
            exponent = group == 0 ? point : Int((Double(point - 1) / Double(group)).rounded(.down)) * group
        }
        var shown = ShownDigits(number, shift: -exponent, decimals: places.decimals.count)
        // 9.99 can become 10.0.
        if shown.whole.count > group, number != 0 {
            exponent += max(1, group)
            shown = ShownDigits(number, shift: -exponent, decimals: places.decimals.count)
        }
        add(shown, places, exponent: exponent, isFull: number == 0)
        return !shown.isZero
    }

    private mutating func add(_ shown: ShownDigits, _ places: DigitPlaces, exponent: Int = 0, isFull: Bool = false) {
        var index = 0, decimal = 0, isBehindPoint = false
        let general = shown.number
        let needed = max(shown.decimals.count, (places.decimals.lastIndex(of: "0") ?? -1) + 1)
        for part in section.parts {
            switch part {
            case .general: look.text += NumberText.general(general)
            case .point:
                if places.whole.isEmpty, !isBehindPoint { look.text += shown.wholeText }
                isBehindPoint = true
                look.text += "."
            case .digit(let sign) where isBehindPoint:
                if decimal < needed {
                    look.text += decimal < shown.decimals.count ? shown.decimals[decimal] : "0"
                } else if sign == "?" {
                    look.text += " "
                }
                decimal += 1
            case .digit(let sign):
                addWhole(shown, at: index, of: places.whole.count, isFull ? "0" : sign)
                index += 1
            case .exponent(let isSigned, let digits):
                let size = String(abs(exponent))
                look.text += "E" + (exponent < 0 ? "-" : isSigned ? "+" : "")
                look.text += String(repeating: "0", count: max(0, digits - size.count)) + size
            default: addPlain(part)
            }
        }
    }

    /// The first place takes all digits that have no place of their own.
    private mutating func addWhole(_ shown: ShownDigits, at index: Int, of count: Int, _ sign: Character) {
        let last = count - 1 - index, digits = shown.whole
        let first = index == 0 ? max(last, digits.count - 1) : last
        for place in stride(from: first, through: last, by: -1) {
            if place < digits.count {
                look.text += digits[digits.count - 1 - place]
            } else if sign == "#" {
                continue
            } else {
                look.text += sign == "0" ? "0" : " "
                if sign == "?" { continue }
            }
            if section.hasGroups, place > 0, place.isMultiple(of: 3) { look.text += "," }
        }
    }

    // MARK: Fractions

    private mutating func addFraction(_ number: Double) -> Bool {
        let parts = section.parts
        guard let slash = parts.firstIndex(of: .slash) else { return false }
        func isDigit(_ part: NumberFormat.Part) -> Bool { if case .digit = part { true } else { false } }
        let top = parts[..<slash].reversed().prefix(while: isDigit).count
        let bottom = parts[(slash + 1)...].prefix(while: isDigit).count
        let start = slash - top
        let hasWhole = parts[..<start].contains(where: isDigit)
        var fixed: Int?
        if slash + 1 < parts.count, case .denominator(let number) = parts[slash + 1] { fixed = number }

        var whole = hasWhole ? number.rounded(.down) : 0
        var (upper, lower) = Self.fraction(number - whole, fixed: fixed, digits: bottom)
        if hasWhole, upper == Double(lower) { (whole, upper, lower) = (whole + 1, 0, fixed ?? 1) }

        let isWhole = hasWhole && upper == 0
        let shown = ShownDigits(whole, shift: 0, decimals: 0)
        let places = DigitPlaces(Array(parts[..<start])).whole.count
        var index = 0
        for part in parts[..<start] {
            guard case .digit(let sign) = part else {
                addPlain(part)
                continue
            }
            // A zero is only left out when a fraction follows.
            addWhole(shown, at: index, of: places, isWhole && index == places - 1 ? "0" : sign)
            index += 1
        }
        let lowerText = String(lower), width = max(bottom, fixed == nil ? 0 : lowerText.count)
        if isWhole {
            look.text += String(repeating: " ", count: top + 1 + width)
        } else {
            let upperText = NumberText.general(upper), pad = parts[start] == .digit("0") ? "0" : " "
            let hasPad = parts[start] != .digit("#")
            look.text += String(repeating: pad, count: hasPad ? max(0, top - upperText.count) : 0)
            look.text += upperText + "/" + lowerText
            let hasEnd = bottom > 0 && parts[slash + 1] != .digit("#")
            look.text += String(repeating: " ", count: hasEnd ? max(0, bottom - lowerText.count) : 0)
        }
        for part in parts[(slash + 1)...] { addPlain(part) }
        return whole != 0 || upper != 0
    }

    /// Excel takes the last step of the continued fraction that has room, not always the nearest one.
    private static func fraction(_ number: Double, fixed: Int?, digits: Int) -> (upper: Double, lower: Int) {
        if let fixed { return ((number * Double(fixed)).rounded(), fixed) }
        let largest = NumberText.power(min(max(digits, 1), 7)) - 1
        var before = (1.0, 0.0), now = (number.rounded(.down), 1.0), rest = number - now.0
        while rest > 1e-9 {
            let turned = 1 / rest, step = turned.rounded(.down)
            let next = (step * now.0 + before.0, step * now.1 + before.1)
            guard next.1 <= largest else { break }
            (before, now, rest) = (now, next, turned - step)
        }
        return (now.0, Int(now.1))
    }

    // MARK: Dates and times

    /// Nil: a day that Excel does not know.
    func time(_ number: Double, _ date1904: Bool) -> NumberFormat.Look? {
        var fraction = 0
        for case .time(.fraction(let digits)) in section.parts { fraction = max(fraction, digits) }
        let scale = NumberText.power(fraction), last = Double(DateParts.lastSerial + 1)
        guard number >= 0, number < last else { return nil }
        // To the last part of a second that is shown.
        let units = (number * 86_400 * scale).rounded()
        let seconds = Int((units / scale).rounded(.down)), part = Int(units) - seconds * Int(scale)
        let clock = Clock(
            day: seconds / 86_400 + (date1904 ? DateParts.shift1904 : 0), seconds: seconds,
            part: part, digits: fraction,
            hasHalf: section.parts.contains { if case .time(.half) = $0 { true } else { false } },
            names: DateNames(section.language)
        )
        guard clock.day <= DateParts.lastSerial else { return nil }
        var writer = self
        for part in section.parts {
            switch part {
            case .time(let part): writer.look.text += clock.text(part)
            case .digit: writer.look.text += "0"
            case .point: writer.look.text += "."
            case .general: writer.look.text += NumberText.general(number)
            default: writer.addPlain(part)
            }
        }
        return writer.look
    }
}

/// The digits of a number after rounding, as Excel sees it: from its first 15 digits.
struct ShownDigits {
    /// Without zeros in front.
    private(set) var whole: [String] = []
    /// Without zeros at the end.
    private(set) var decimals: [String] = []
    let number: Double

    var isZero: Bool { whole.isEmpty && decimals.isEmpty }
    var wholeText: String { whole.joined() }

    /// - Parameter shift: how many places the point moves to the right.
    init(_ number: Double, shift: Int, decimals count: Int) {
        self.number = number
        guard number != 0, number.isFinite else { return }
        let known = NumberText.digits(number, count: 15), length = known.point + shift + count
        guard length >= 0 else { return }
        var digits = known.digits.prefix(length).map { Int($0) - 48 }
        digits += Array(repeating: 0, count: length - digits.count)
        if length < known.digits.count, known.digits[length] >= 53 {
            var place = length - 1
            while place >= 0, digits[place] == 9 {
                digits[place] = 0
                place -= 1
            }
            if place >= 0 { digits[place] += 1 } else { digits.insert(1, at: 0) }
        }
        // In front of the decimals there may be zeros that are not among the digits.
        if digits.count < count { digits = Array(repeating: 0, count: count - digits.count) + digits }
        let split = digits.count - count
        whole = digits[..<split].drop { $0 == 0 }.map(String.init)
        var end = Array(digits[split...])
        while end.last == 0 { end.removeLast() }
        decimals = end.map(String.init)
    }
}

/// The places for digits in a section, in front of the point and behind it.
private struct DigitPlaces {
    private(set) var whole: [Character] = []
    private(set) var decimals: [Character] = []
    var count: Int { whole.count + decimals.count }

    init(_ parts: [NumberFormat.Part]) {
        var isBehindPoint = false
        for part in parts {
            if part == .point { isBehindPoint = true }
            guard case .digit(let sign) = part else { continue }
            if isBehindPoint { decimals.append(sign) } else { whole.append(sign) }
        }
    }
}
