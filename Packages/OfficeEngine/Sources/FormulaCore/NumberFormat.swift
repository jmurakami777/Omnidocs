/// How a cell shows its value, such as `#,##0.00;[Red]-#,##0.00`.
public struct NumberFormat: Hashable, Sendable {
    /// What stands in the cell.
    public struct Look: Equatable, Sendable {
        public var text: String
        /// A sign that is repeated at this place until the cell is full.
        public var fill: (place: Int, sign: Character)? {
            get { fillPlace.map { ($0, fillSign) } }
            set { (fillPlace, fillSign) = (newValue?.place, newValue?.sign ?? " ") }
        }
        /// Such as "Red".
        public var color: String?

        private var fillPlace: Int?
        private var fillSign: Character = " "

        init(_ text: String, color: String? = nil) {
            self.text = text
            self.color = color
        }
    }

    enum Part: Hashable, Sendable {
        case literal(String)
        /// A space as wide as this sign.
        case space(Character)
        case fill(Character)
        /// 0, # or ?
        case digit(Character)
        case point, percent, slash
        case exponent(isSigned: Bool, digits: Int)
        /// The number after a "/" that does not change.
        case denominator(Int)
        /// The whole text of the cell.
        case text
        case general
        case time(TimePart)
    }

    enum TimePart: Hashable, Sendable {
        case year(Int), month(Int), day(Int), hour(Int), minute(Int), second(Int)
        /// Tenths, hundredths and thousandths.
        case fraction(Int)
        /// All hours, minutes or seconds, also more than a day.
        case allHours(Int), allMinutes(Int), allSeconds(Int)
        case half(isShort: Bool)
    }

    struct Condition: Hashable, Sendable {
        let sign: String
        let number: Double

        func holds(for value: Double) -> Bool {
            switch sign {
            case "<": value < number
            case ">": value > number
            case "<=": value <= number
            case ">=": value >= number
            case "=": value == number
            default: value != number
            }
        }

        /// Then the format says itself that the number is negative.
        var isOnlyForNegative: Bool { sign == "<" && number <= 0 || sign == "<=" && number < 0 }
    }

    struct Section: Hashable, Sendable {
        var parts: [Part] = []
        var color: String?
        var condition: Condition?
        var language: Int?
        /// Thousands are divided by commas.
        var hasGroups = false
        /// How often the number is divided by 1,000.
        var thousands = 0

        var isTime: Bool { parts.contains { if case .time = $0 { true } else { false } } }
        var hasDigits: Bool { parts.contains { if case .digit = $0 { true } else { false } } }
        var isText: Bool { parts.contains(.text) }
    }

    public static let general = NumberFormat("General")
    public static let text = NumberFormat("@")

    public let code: String
    let sections: [Section]

    public init(_ code: String) {
        self.code = code
        sections = NumberFormatParser.sections(of: code)
    }

    public static func == (left: NumberFormat, right: NumberFormat) -> Bool { left.code == right.code }
    public func hash(into hasher: inout Hasher) { hasher.combine(code) }

    public var isGeneral: Bool { sections.count == 1 && sections[0].parts == [.general] }
    public var isTime: Bool { sections[0].isTime }
    /// What is typed into such a cell stays a text.
    public var isText: Bool { sections.count == 1 && sections[0].parts == [.text] }

    /// Without the signs that fill the cell. Nil: it cannot be shown, such as a day before 1900.
    public func text(_ value: CellValue, date1904: Bool = false) -> String? { look(value, date1904: date1904)?.text }

    public func look(_ value: CellValue, date1904: Bool = false) -> Look? {
        switch value {
        case .empty: Look("")
        case .bool, .error: Look(value.text)
        case .text(let text): look(of: text)
        case .number(let number): look(of: number, date1904)
        }
    }

    private func look(of text: String) -> Look {
        let own = sections.count > 3 ? sections[3] : sections.last { $0.isText }
        guard let own, own.isText || sections.count > 3 else { return Look(text) }
        return SectionWriter(own).text(text)
    }

    private func look(of number: Double, _ date1904: Bool) -> Look? {
        guard number.isFinite else { return Look(CellError.number.rawValue) }
        let (section, hidesSign) = section(for: number)
        // A format only for texts, such as "@".
        if section.isText { return SectionWriter(section).text(NumberText.general(number)) }
        if section.isTime { return SectionWriter(section).time(number, date1904) }
        return SectionWriter(section).number(hidesSign ? abs(number) : number)
    }

    /// The second value: whether the format itself shows that a number is negative.
    private func section(for number: Double) -> (Section, Bool) {
        let usable = Array(sections.prefix(3))
        if usable.contains(where: { $0.condition != nil }) {
            for section in usable where section.condition?.holds(for: number) == true {
                return (section, section.condition?.isOnlyForNegative == true)
            }
            return (usable.last { $0.condition == nil } ?? usable[usable.count - 1], false)
        }
        if number < 0, usable.count > 1 { return (usable[1], true) }
        if number == 0, usable.count > 2 { return (usable[2], false) }
        return (usable[0], false)
    }
}

/// Cuts the code of a format into its parts.
struct NumberFormatParser {
    private var rest: Substring
    private var section = NumberFormat.Section()

    static func sections(of code: String) -> [NumberFormat.Section] {
        var parser = NumberFormatParser(rest: Substring(code))
        var sections: [NumberFormat.Section] = []
        while parser.readSection() {
            sections.append(parser.finished())
            parser.section = NumberFormat.Section()
        }
        sections.append(parser.finished())
        return sections
    }

    private init(rest: Substring) { self.rest = rest }

    /// - Returns: whether another section follows.
    private mutating func readSection() -> Bool {
        while let sign = rest.first {
            if rest.prefix(7).lowercased() == "general" {
                rest = rest.dropFirst(7)
                section.parts.append(.general)
                continue
            }
            rest = rest.dropFirst()
            switch sign {
            case ";": return true
            case "\"":
                section.parts.append(.literal(String(rest.prefix { $0 != "\"" })))
                rest = rest.drop { $0 != "\"" }.dropFirst()
            case "\\": if let next = rest.popFirst() { section.parts.append(.literal(String(next))) }
            case "_": if let next = rest.popFirst() { section.parts.append(.space(next)) }
            case "*": if let next = rest.popFirst() { section.parts.append(.fill(next)) }
            case "[": readBrackets()
            case "0", "#", "?": section.parts.append(.digit(sign))
            case ".": readPoint()
            case ",": readComma()
            case "%": section.parts.append(.percent)
            case "@": section.parts.append(.text)
            case "/": readSlash()
            case "E" where rest.first == "+" || rest.first == "-", "e" where rest.first == "+" || rest.first == "-":
                let isSigned = rest.popFirst() == "+", digits = rest.prefix { $0 == "0" || $0 == "#" }
                rest = rest.dropFirst(digits.count)
                section.parts.append(.exponent(isSigned: isSigned, digits: digits.count))
            default: readLetter(sign)
            }
        }
        return false
    }

    private mutating func readBrackets() {
        let inside = String(rest.prefix { $0 != "]" }), small = inside.lowercased()
        rest = rest.drop { $0 != "]" }.dropFirst()
        if let first = small.first, "hms".contains(first), small.allSatisfy({ $0 == first }) {
            let count = small.count
            let part: NumberFormat.TimePart = switch first {
            case "h": .allHours(count)
            case "m": .allMinutes(count)
            default: .allSeconds(count)
            }
            section.parts.append(.time(part))
        } else if inside.hasPrefix("$") {
            let parts = inside.dropFirst().split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
            if !parts[0].isEmpty { section.parts.append(.literal(String(parts[0]))) }
            if parts.count > 1 { section.language = Int(parts[1].suffix(4), radix: 16) }
        } else if let sign = ["<>", "<=", ">=", "<", ">", "="].first(where: { inside.hasPrefix($0) }) {
            if let number = Double(inside.dropFirst(sign.count).trimmingPrefix(" ")) {
                section.condition = NumberFormat.Condition(sign: sign, number: number)
            }
        } else if small.hasPrefix("color") || Self.colors.contains(small) {
            section.color = inside
        }
    }

    private static let colors: Set<String> = [
        "black", "blue", "cyan", "green", "magenta", "red", "white", "yellow",
    ]

    /// After seconds it begins the tenths.
    private mutating func readPoint() {
        let zeros = rest.prefix { $0 == "0" }.count
        let isAfterSeconds = switch section.parts.last {
        case .time(.second), .time(.allSeconds): true
        default: false
        }
        guard isAfterSeconds, zeros > 0 else { return section.parts.append(.point) }
        rest = rest.dropFirst(zeros)
        section.parts.append(.time(.fraction(min(zeros, 3))))
    }

    /// Between digits it divides groups. Behind them it divides the number.
    private mutating func readComma() {
        guard section.hasDigits else { return section.parts.append(.literal(",")) }
        guard case .digit = section.parts.last else {
            if section.thousands > 0 { section.thousands += 1 } else { section.parts.append(.literal(",")) }
            return
        }
        if let next = rest.first, "0#?".contains(next) { section.hasGroups = true } else { section.thousands += 1 }
        while rest.first == "," {
            rest = rest.dropFirst()
            section.thousands += 1
        }
    }

    private mutating func readSlash() {
        guard section.hasDigits, !section.isTime else { return section.parts.append(.literal("/")) }
        section.parts.append(.slash)
        let digits = rest.prefix { ("0"..."9").contains($0) }
        guard let number = Int(digits), number > 0 else { return }
        rest = rest.dropFirst(digits.count)
        section.parts.append(.denominator(number))
    }

    private mutating func readLetter(_ sign: Character) {
        let small = Character(sign.lowercased())
        guard "ymdhsa".contains(small) else { return section.parts.append(.literal(String(sign))) }
        if small == "a" {
            for (word, isShort) in [("am/pm", false), ("a/p", true)]
            where (String(sign) + rest.prefix(word.count - 1)).lowercased() == word {
                rest = rest.dropFirst(word.count - 1)
                return section.parts.append(.time(.half(isShort: isShort)))
            }
            // The day of the week in East Asia.
            let count = 1 + rest.prefix { $0 == "a" }.count
            guard count == 3 || count == 4 else { return section.parts.append(.literal(String(sign))) }
            rest = rest.dropFirst(count - 1)
            section.language = section.language ?? 0x412
            return section.parts.append(.time(.day(count)))
        }
        let more = rest.prefix { $0.lowercased() == String(small) }.count
        rest = rest.dropFirst(more)
        let part: NumberFormat.TimePart = switch small {
        case "y": .year(more + 1)
        case "m": .month(more + 1)
        case "d": .day(more + 1)
        case "h": .hour(more + 1)
        default: .second(more + 1)
        }
        section.parts.append(.time(part))
    }

    /// An "m" next to hours or seconds means minutes.
    private func finished() -> NumberFormat.Section {
        var section = section
        let times = section.parts.indices.filter { if case .time = section.parts[$0] { true } else { false } }
        for (order, index) in times.enumerated() {
            guard case .time(.month(let count)) = section.parts[index], count < 3 else { continue }
            let before = order > 0 ? section.parts[times[order - 1]] : nil
            let after = order + 1 < times.count ? section.parts[times[order + 1]] : nil
            let isAfterHours = switch before {
            case .time(.hour), .time(.allHours): true
            default: false
            }
            let isBeforeSeconds = switch after {
            case .time(.second), .time(.allSeconds): true
            default: false
            }
            if isAfterHours || isBeforeSeconds { section.parts[index] = .time(.minute(count)) }
        }
        return section
    }
}
