/// A condition such as ">5" or "a*", as SUMIF and the filter use it.
package struct Criterion {
    private enum Test {
        case number(Double), bool(Bool), error(CellError), words(Wildcards), text(String)
        /// Cells with nothing in them.
        case empty
        /// Also texts without a letter.
        case blank
    }

    private let test: Test
    private let sign: String

    package init(_ value: CellValue) {
        switch value {
        case .empty: self.init(.number(0), "=")
        case .number(let number): self.init(.number(number), "=")
        case .bool(let bool): self.init(.bool(bool), "=")
        case .error(let error): self.init(.error(error), "=")
        case .text(let text): self.init(text)
        }
    }

    private init(_ test: Test, _ sign: String) {
        self.test = test
        self.sign = sign
    }

    private init(_ text: String) {
        let sign = ["<>", "<=", ">=", "=", "<", ">"].first { text.hasPrefix($0) }
        let rest = String(text.dropFirst(sign?.count ?? 0))
        self.sign = sign ?? "="
        if rest.isEmpty {
            test = sign == nil ? .blank : .empty
        } else if let number = NumberText.read(rest)?.number {
            test = .number(number)
        } else if rest.folded == "true" || rest.folded == "false" {
            test = .bool(rest.folded == "true")
        } else if let error = CellError(rawValue: rest.uppercased()) {
            test = .error(error)
        } else {
            test = self.sign == "=" || self.sign == "<>" ? .words(Wildcards(rest)) : .text(rest)
        }
    }

    package func matches(_ value: CellValue) -> Bool {
        switch sign {
        case "=": isEqual(value)
        case "<>": !isEqual(value)
        default: isInOrder(value)
        }
    }

    private func isEqual(_ value: CellValue) -> Bool {
        switch (test, value) {
        case (.number, .number), (.number, .text):
            guard case .number(let wanted) = test else { return false }
            if case .text(let text) = value { return NumberText.read(text)?.number == wanted }
            return value.compared(to: .number(wanted)) == 0
        case (.bool(let wanted), .bool(let bool)): return wanted == bool
        case (.error(let wanted), .error(let error)): return wanted == error
        case (.words(let words), .text(let text)): return words.matches(text)
        case (.empty, _): return value == .empty
        case (.blank, _): return value == .empty || value == .text("")
        default: return false
        }
    }

    /// Only values of the same kind have an order.
    private func isInOrder(_ value: CellValue) -> Bool {
        let order: Int? = switch (test, value) {
        case (.number(let wanted), .number): value.compared(to: .number(wanted))
        case (.text(let wanted), .text): value.compared(to: .text(wanted))
        case (.bool(let wanted), .bool): value.compared(to: .bool(wanted))
        default: nil
        }
        guard let order else { return false }
        switch sign {
        case "<": return order < 0
        case ">": return order > 0
        case "<=": return order <= 0
        default: return order >= 0
        }
    }
}

/// A text in which ? stands for one sign and * for any number of them. ~ takes away their meaning.
struct Wildcards {
    private enum Part: Equatable { case sign(UInt16), one, any }

    private let parts: [Part]
    /// Nothing but letters.
    let isPlain: Bool

    init(_ pattern: String) {
        var parts: [Part] = [], isEscaped = false
        for unit in pattern.folded.utf16 {
            switch unit {
            case 126 where !isEscaped:
                isEscaped = true
                continue
            case 42 where !isEscaped: if parts.last != .any { parts.append(.any) }
            case 63 where !isEscaped: parts.append(.one)
            default:
                // A ~ in front of any other sign is only a ~.
                if isEscaped, unit != 42, unit != 63, unit != 126 { parts.append(.sign(126)) }
                parts.append(.sign(unit))
            }
            isEscaped = false
        }
        if isEscaped { parts.append(.sign(126)) }
        self.parts = parts
        isPlain = !parts.contains(.any) && !parts.contains(.one) && !pattern.contains("~")
    }

    func matches(_ text: String) -> Bool { length(in: Array(text.folded.utf16), at: 0, toEnd: true) != nil }

    /// - Returns: the place where it begins, counted in UTF-16.
    func first(in text: String, from start: Int) -> Int? {
        let units = Array(text.folded.utf16)
        guard start <= units.count else { return nil }
        return (start...units.count).first { length(in: units, at: $0, toEnd: false) != nil }
    }

    /// Goes back to the last * when something does not fit, so that it never takes long.
    private func length(in units: [UInt16], at start: Int, toEnd: Bool) -> Int? {
        var unit = start, part = 0, star: (part: Int, unit: Int)?
        while true {
            if part == parts.count, !toEnd || unit == units.count { return unit - start }
            if part < parts.count, parts[part] == .any {
                star = (part, unit)
                part += 1
                continue
            }
            if part < parts.count, unit < units.count, parts[part] == .one || parts[part] == .sign(units[unit]) {
                part += 1
                unit += 1
                continue
            }
            guard let last = star, last.unit < units.count else { return nil }
            star = (last.part, last.unit + 1)
            (part, unit) = (last.part + 1, last.unit + 1)
        }
    }
}
