import Foundation

extension FunctionList {
    private static let areas: @Sendable (Int) -> Function.Kind = { _ in .area }

    static func addTexts(to list: inout FunctionList) {
        addParts(to: &list)
        addSearch(to: &list)
        addSigns(to: &list)
        addNumbersAsTexts(to: &list)
        list.addText("LOWER", 1...1) { changed(try $0.text(0)) { $0.properties.lowercaseMapping } }
        list.addText("UPPER", 1...1) { changed(try $0.text(0)) { $0.properties.uppercaseMapping } }
        list.addText("PROPER", 1...1) { arguments in
            var isInside = false
            return changed(try arguments.text(0)) { scalar in
                defer { isInside = scalar.properties.isAlphabetic }
                return isInside ? scalar.properties.lowercaseMapping : scalar.properties.uppercaseMapping
            }
        }
        list.addText("TRIM", 1...1) { try $0.text(0).split(separator: " ").joined(separator: " ") }
        list.addText("CLEAN", 1...1) { arguments in
            var kept = String.UnicodeScalarView()
            for scalar in try arguments.text(0).unicodeScalars where scalar.value >= 32 { kept.append(scalar) }
            return String(kept)
        }
        list.addText("CONCATENATE", 1...most) { arguments in
            try (0..<arguments.count).map { try arguments.text($0) }.joined()
        }
        list.addText("CONCAT", 1...most, areas) { try texts($0, from: 0).joined() }
        list.addText("TEXTJOIN", 3...most, { $0 < 2 ? .one : .area }) { arguments in
            let skipsEmpty = try arguments.bool(1), texts = try texts(arguments, from: 2)
            return (skipsEmpty ? texts.filter { !$0.isEmpty } : texts).joined(separator: try arguments.text(0))
        }
        list.addText("REPT", 2...2) { arguments in
            let text = try arguments.text(0), times = try arguments.number(1).rounded(.towardZero)
            guard (0...32_767).contains(times), text.utf16.count * Int(times) <= 32_767 else { throw CellError.value }
            return String(repeating: text, count: Int(times))
        }
        list.addBool("EXACT", 2...2) { try $0.text(0) == $0.text(1) }
    }

    /// Only where one letter stays one letter: Excel leaves "ß" alone.
    private static func changed(_ text: String, _ change: (Unicode.Scalar) -> String) -> String {
        var new = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            let mapped = change(scalar).unicodeScalars
            new.append(mapped.count == 1 ? mapped.first ?? scalar : scalar)
        }
        return String(new)
    }

    /// Every cell, row by row, also the empty ones.
    private static func texts(_ arguments: Arguments, from start: Int) throws -> [String] {
        var texts: [String] = []
        for index in start..<arguments.count {
            let block = try arguments.block(index)
            for row in 0..<max(1, block.usedRows) {
                for column in 0..<max(1, block.usedColumns) { texts.append(try Coercion.text(block[row, column])) }
            }
        }
        return texts
    }

    // MARK: Parts of texts

    private static func addParts(to list: inout FunctionList) {
        list.addText("LEFT", 1...2) { arguments in
            let text = Array(try arguments.text(0).utf16), count = try arguments.whole(1, or: 1)
            guard count >= 0 else { throw CellError.value }
            return String(units: text.prefix(count))
        }
        list.addText("RIGHT", 1...2) { arguments in
            let text = Array(try arguments.text(0).utf16), count = try arguments.whole(1, or: 1)
            guard count >= 0 else { throw CellError.value }
            return String(units: text.suffix(count))
        }
        list.addText("MID", 3...3) { arguments in
            let text = Array(try arguments.text(0).utf16)
            let start = try arguments.whole(1), count = try arguments.whole(2)
            guard start >= 1, count >= 0 else { throw CellError.value }
            return String(units: text.dropFirst(start - 1).prefix(count))
        }
        list.addNumber("LEN", 1...1) { Double(try $0.text(0).utf16.count) }
        list.addText("REPLACE", 4...4) { arguments in
            let text = Array(try arguments.text(0).utf16), new = try arguments.text(3)
            let start = try arguments.whole(1), count = try arguments.whole(2)
            guard start >= 1, count >= 0 else { throw CellError.value }
            let rest = text.dropFirst(start - 1).dropFirst(count)
            return String(units: text.prefix(start - 1)) + new + String(units: rest)
        }
    }

    // MARK: Search

    private static func addSearch(to list: inout FunctionList) {
        list.addNumber("FIND", 2...3) { arguments in
            let wanted = Array(try arguments.text(0).utf16), text = Array(try arguments.text(1).utf16)
            let start = try arguments.whole(2, or: 1) - 1
            guard start >= 0, start + wanted.count <= text.count,
                let place = (start...text.count - wanted.count).first(where: { text[$0...].starts(with: wanted) })
            else { throw CellError.value }
            return Double(place + 1)
        }
        list.addNumber("SEARCH", 2...3) { arguments in
            let words = Wildcards(try arguments.text(0)), start = try arguments.whole(2, or: 1) - 1
            guard start >= 0, let place = words.first(in: try arguments.text(1), from: start) else {
                throw CellError.value
            }
            return Double(place + 1)
        }
        list.addText("SUBSTITUTE", 3...4) { arguments in
            let text = try arguments.text(0), old = try arguments.text(1), new = try arguments.text(2)
            guard !old.isEmpty else { return text }
            guard arguments.count > 3 else { return replaced(old, with: new, in: text, only: nil) }
            let number = try arguments.whole(3)
            guard number >= 1 else { throw CellError.value }
            return replaced(old, with: new, in: text, only: number)
        }
    }

    private static func replaced(_ old: String, with new: String, in text: String, only number: Int?) -> String {
        let text = Array(text.utf16), old = Array(old.utf16), new = Array(new.utf16)
        var result: [UInt16] = [], place = 0, count = 0
        while place < text.count {
            guard text[place] == old[0], text[place...].starts(with: old) else {
                result.append(text[place])
                place += 1
                continue
            }
            count += 1
            result += number == nil || number == count ? new : old
            place += old.count
        }
        return String(units: result)
    }

    // MARK: Single signs

    /// The signs from 128 to 159 of Windows.
    private static let windows: [Int: UInt32] = [
        128: 0x20AC, 130: 0x201A, 131: 0x0192, 132: 0x201E, 133: 0x2026, 134: 0x2020, 135: 0x2021, 136: 0x02C6,
        137: 0x2030, 138: 0x0160, 139: 0x2039, 140: 0x0152, 142: 0x017D, 145: 0x2018, 146: 0x2019, 147: 0x201C,
        148: 0x201D, 149: 0x2022, 150: 0x2013, 151: 0x2014, 152: 0x02DC, 153: 0x2122, 154: 0x0161, 155: 0x203A,
        156: 0x0153, 158: 0x017E, 159: 0x0178,
    ]

    private static func addSigns(to list: inout FunctionList) {
        list.addText("CHAR", 1...1) { arguments in
            let code = try arguments.whole(0)
            guard (1...255).contains(code), let scalar = Unicode.Scalar(windows[code] ?? UInt32(code)) else {
                throw CellError.value
            }
            return String(Character(scalar))
        }
        list.addNumber("CODE", 1...1) { arguments in
            guard let first = try arguments.text(0).unicodeScalars.first else { throw CellError.value }
            if let known = windows.first(where: { $0.value == first.value }) { return Double(known.key) }
            return first.value < 256 ? Double(first.value) : 63
        }
        list.addText("UNICHAR", 1...1) { arguments in
            let code = try arguments.whole(0)
            guard code > 0, code <= 0x10FFFF, let scalar = Unicode.Scalar(UInt32(code)) else { throw CellError.value }
            return String(Character(scalar))
        }
        list.addNumber("UNICODE", 1...1) { arguments in
            guard let first = try arguments.text(0).unicodeScalars.first else { throw CellError.value }
            return Double(first.value)
        }
    }

    // MARK: Numbers as texts

    private static func addNumbersAsTexts(to list: inout FunctionList) {
        list.addNumber("VALUE", 1...1) { try $0.number(0) }
        list.addNumber("NUMBERVALUE", 1...3) { arguments in
            let point = arguments.has(1) ? try arguments.text(1).first : "."
            let group = arguments.has(2) ? try arguments.text(2).first : ","
            guard let point, let group, point != group else { throw CellError.value }
            var text = try arguments.text(0).filter { $0 != " " && $0 != group }, parts = 1.0
            while text.last == "%" {
                text.removeLast()
                parts *= 100
            }
            if text.isEmpty { return 0 }
            guard let number = Double(text.replacing(String(point), with: ".")), number.isFinite else {
                throw CellError.value
            }
            return number / parts
        }
        list.addText("FIXED", 1...3) { arguments in
            let digits = try arguments.whole(1, or: 2), isPlain = try arguments.bool(2)
            guard abs(digits) <= 127 else { throw CellError.value }
            let number = Rounding.round(try arguments.number(0), digits, .nearest)
            let decimals = digits > 0 ? "." + String(repeating: "0", count: digits) : ""
            return NumberFormat((isPlain ? "0" : "#,##0") + decimals).text(.number(number)) ?? ""
        }
        list.addText("DOLLAR", 1...2) { arguments in
            let digits = try arguments.whole(1, or: 2)
            guard abs(digits) <= 127 else { throw CellError.value }
            let number = Rounding.round(try arguments.number(0), digits, .nearest)
            let decimals = digits > 0 ? "." + String(repeating: "0", count: digits) : ""
            return NumberFormat("$#,##0\(decimals);($#,##0\(decimals))").text(.number(number)) ?? ""
        }
        list.addText("TEXT", 2...2) { arguments in
            var value = try arguments.value(0)
            if case .error(let error) = value { throw error }
            if case .text(let text) = value, let reading = NumberText.read(text) { value = .number(reading.number) }
            if value == .empty { value = .number(0) }
            let code = try arguments.text(1)
            if code.isEmpty { return "" }
            guard let text = NumberFormat(code).text(value, date1904: arguments.context.date1904) else {
                throw CellError.value
            }
            return text
        }
    }
}

extension String {
    /// A sign outside the first 65,536 has two units. Half of one is left out.
    fileprivate init(units: some Sequence<UInt16>) {
        var units = Array(units)
        if let first = units.first, UTF16.isTrailSurrogate(first) { units.removeFirst() }
        if let last = units.last, UTF16.isLeadSurrogate(last) { units.removeLast() }
        self = String(decoding: units, as: UTF16.self)
    }
}
