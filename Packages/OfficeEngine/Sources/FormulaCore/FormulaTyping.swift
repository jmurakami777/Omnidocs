/// Helps somebody who is typing a formula. All texts begin with "=", and all places count as in UTF-16, like the text
/// fields of iOS.
public enum FormulaTyping {
    /// Cells that the formula names.
    public struct Mention: Hashable, Sendable {
        public let place: Range<Int>
        public let reference: CellReference
    }

    /// A text with the cursor at the end of what is new.
    public struct Change: Hashable, Sendable {
        public let text: String
        /// What is new.
        public let place: Range<Int>
    }

    /// Every function that the app can calculate, from A to Z.
    public static let functions: [String] = (Array(FunctionList.all.keys) + ChoiceFunctions.all.keys).sorted()

    public static func isFormula(_ text: String) -> Bool { text.hasPrefix("=") }

    private static func tokens(_ text: String) -> [(token: FormulaToken, place: Range<Int>)] {
        guard isFormula(text) else { return [] }
        var start = 1
        return FormulaScanner.tokens(of: String(text.dropFirst())).map { token in
            let place = start..<start + token.text.utf16.count
            start = place.upperBound
            return (token, place)
        }
    }

    public static func mentions(in text: String) -> [Mention] {
        tokens(text).compactMap { token, place in
            guard case .reference(let reference) = token.kind else { return nil }
            return Mention(place: place, reference: reference)
        }
    }

    /// Puts the name of cells into a formula when somebody touches them.
    /// - Parameter pointed: what the last touch has written. The next one replaces it.
    /// - Returns: nil when no cells can stand at this place. Then the formula is complete.
    public static func point(
        to reference: CellReference, in text: String, at cursor: Int, replacing pointed: Range<Int>?
    ) -> Change? {
        guard isFormula(text), cursor > 0 else { return nil }
        if let pointed, pointed.upperBound == cursor { return replaced(pointed, in: text, by: reference.text) }
        let before = tokens(text).last { $0.place.lowerBound < cursor && $0.token.kind != .space }
        if let before {
            guard before.place.upperBound <= cursor, case .sign(let sign) = before.token.kind else { return nil }
            guard ![")", "%", "}"].contains(sign) else { return nil }
        }
        return replaced(cursor..<cursor, in: text, by: reference.text)
    }

    /// The functions that begin with the letters in front of the cursor.
    public static func suggestions(for text: String, at cursor: Int, most: Int = 12) -> [String] {
        guard let word = word(in: text, before: cursor) else { return [] }
        let start = word.name.uppercased()
        return Array(functions.lazy.filter { $0.hasPrefix(start) }.prefix(most))
    }

    /// Puts a function with its bracket in the place of the letters in front of the cursor.
    public static func complete(_ function: String, in text: String, at cursor: Int) -> Change {
        let text = isFormula(text) ? text : "="
        let end = min(cursor, text.utf16.count)
        let place = word(in: text, before: end)?.place ?? max(end, 1)..<max(end, 1)
        return replaced(place, in: text, by: function + "(")
    }

    private static func word(in text: String, before cursor: Int) -> (name: String, place: Range<Int>)? {
        guard let found = tokens(text).last(where: { $0.place.lowerBound < cursor }) else { return nil }
        guard found.place.upperBound == cursor else { return nil }
        switch found.token.kind {
        case .name(let name, nil): return (name, found.place)
        // "LOG10" looks like a cell, and so does "DAY1" on the way to something else.
        case .reference(let reference) where reference.sheet == nil && reference.end == nil:
            return (String(found.token.text), found.place)
        default: return nil
        }
    }

    public static func replaced(_ place: Range<Int>, in text: String, by new: String) -> Change {
        let units = Array(text.utf16)
        let start = String(decoding: units[..<min(place.lowerBound, units.count)], as: UTF16.self)
        let end = String(decoding: units[min(place.upperBound, units.count)...], as: UTF16.self)
        return Change(text: start + new + end, place: place.lowerBound..<place.lowerBound + new.utf16.count)
    }

    /// Closes the brackets that somebody has forgotten.
    public static func closed(_ text: String) -> String {
        let signs = tokens(text).compactMap { token, _ -> String? in
            if case .sign(let sign) = token.kind { sign } else { nil }
        }
        let missing = signs.count { $0 == "(" } - signs.count { $0 == ")" }
        return missing > 0 ? text + String(repeating: ")", count: missing) : text
    }
}
