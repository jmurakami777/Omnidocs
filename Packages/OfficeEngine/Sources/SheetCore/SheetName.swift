/// The rules of Excel for the names of sheets.
public enum SheetName {
    private static let longest = 31
    private static let forbidden: Set<Character> = ["\\", "/", "?", "*", "[", "]", ":"]

    /// A name that Excel accepts, close to the wanted one, and different from the others.
    public static func free(_ wanted: String, among others: [String]) -> String {
        let known = Set(others.map { $0.lowercased() })
        let name = allowed(wanted)
        if !known.contains(name.lowercased()) { return name }
        for number in 2... {
            let ending = " (\(number))"
            let next = shortened(name, to: longest - ending.count) + ending
            if !known.contains(next.lowercased()) { return next }
        }
        return name
    }

    private static func allowed(_ wanted: String) -> String {
        let signs = wanted.map { character in
            let isAllowed = !forbidden.contains(character)
                && character.unicodeScalars.allSatisfy { $0.properties.generalCategory != .control }
            return isAllowed ? character : " "
        }
        let name = trimmed(shortened(trimmed(String(signs)), to: longest))
        // Excel keeps this one for itself.
        return name.isEmpty || name.lowercased() == "history" ? "Sheet" : name
    }

    /// An apostrophe at the beginning or the end is not allowed either.
    private static func trimmed(_ name: String) -> String {
        let isWaste: (Character) -> Bool = { $0.isWhitespace || $0 == "'" }
        let start = name.drop(while: isWaste)
        return String(start.reversed().drop(while: isWaste).reversed())
    }

    /// Excel counts like Windows does.
    private static func shortened(_ name: String, to length: Int) -> String {
        var count = 0
        return String(name.prefix { character in
            count += character.utf16.count
            return count <= length
        })
    }
}

/// The names of cells, such as "AB12".
public enum CellName {
    /// "A" for 0, "Z" for 25, "AA" for 26.
    public static func column(_ index: Int) -> String {
        var number = index + 1, letters: [Character] = []
        while number > 0 {
            number -= 1
            letters.append(Character(UnicodeScalar(UInt8(65 + number % 26))))
            number /= 26
        }
        return String(letters.reversed())
    }
}
