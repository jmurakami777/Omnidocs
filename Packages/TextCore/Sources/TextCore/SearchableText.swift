import Foundation

/// A text in which words are found whatever their case and accents are, also when they go on in the next line.
public struct SearchableText: Sendable {
    /// What the user looks for. The words have to follow one another.
    public struct Phrase: Equatable, Sendable {
        /// Nobody looks for more. A pasted page of text must not become a question that takes minutes.
        private static let limit = 500

        fileprivate let units: [UInt16]

        public init(_ typed: String) {
            let words = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(Self.limit)
            units = SearchableText(String(words)).units
        }

        public var isEmpty: Bool { units.isEmpty }
    }

    private static let space: UInt16 = 0x20, lineEnd: UInt16 = 0x0A, softHyphen: UInt16 = 0xAD
    private static let hyphens: Set<UInt16> = [0x2D, softHyphen, 0x2010, 0x2011]
    /// Old fonts have these pairs of letters as one: "ﬁ" for "fi".
    private static let joinedLetters: ClosedRange<Unicode.Scalar> = "\u{FB00}"..."\u{FB06}"

    /// In the form in which texts are compared. Several spaces are one, a line end stays a line end.
    private let units: [UInt16]
    /// Where the character of each unit starts in the original text.
    private let offsets: [Int32]

    public init(_ text: String) {
        var units: [UInt16] = [], offsets: [Int32] = []
        units.reserveCapacity(text.utf8.count)
        offsets.reserveCapacity(text.utf8.count + 1)
        var known: [Character: [UInt16]] = [:]
        var offset: Int32 = 0
        for character in text {
            defer { offset += Int32(character.utf16.count) }
            if units.last == Self.softHyphen, !character.isNewline {
                units.removeLast()
                offsets.removeLast()
            }
            if character.isWhitespace {
                let unit = character.isNewline ? Self.lineEnd : Self.space
                if let last = units.last, last == Self.space || last == Self.lineEnd {
                    units[units.count - 1] = min(last, unit)
                } else {
                    units.append(unit)
                    offsets.append(offset)
                }
                continue
            }
            let folded = known[character] ?? Self.folded(character)
            known[character] = folded
            units += folded
            offsets += repeatElement(offset, count: folded.count)
        }
        offsets.append(offset)
        self.units = units
        self.offsets = offsets
    }

    private static func folded(_ character: Character) -> [UInt16] {
        let isJoined = character.unicodeScalars.contains { joinedLetters.contains($0) }
        let text = isJoined ? String(character).decomposedStringWithCompatibilityMapping : String(character)
        return Array(SearchText.folded(text).utf16)
    }

    /// Where the phrase stands in the original text, in UTF-16.
    public func ranges(of phrase: Phrase, limit: Int = .max) -> [Range<Int>] {
        guard let first = phrase.units.first else { return [] }
        var ranges: [Range<Int>] = []
        var start = 0
        while start < units.count, ranges.count < limit {
            if units[start] == first, let end = end(of: phrase.units, from: start) {
                ranges.append(Int(offsets[start])..<Int(originalEnd(of: end - 1)))
                start = end
            } else {
                start += 1
            }
        }
        return ranges
    }

    private func end(of phrase: [UInt16], from start: Int) -> Int? {
        var position = start
        for unit in phrase {
            if position < units.count, units[position] != unit, unit != Self.space { position = nextLine(position) }
            guard position < units.count else { return nil }
            let found = units[position] == Self.lineEnd ? Self.space : units[position]
            guard found == unit else { return nil }
            position += 1
        }
        return position
    }

    /// Where a word goes on that does not end with its line. Korean, Chinese and Japanese words are simply cut,
    /// all others get a hyphen.
    private func nextLine(_ position: Int) -> Int {
        if Self.hyphens.contains(units[position]), position + 1 < units.count, units[position + 1] == Self.lineEnd {
            return position + 2
        }
        guard units[position] == Self.lineEnd, position > 0, position + 1 < units.count else { return position }
        let last = units[position - 1], next = units[position + 1]
        let goesOn = Self.hyphens.contains(last) || (Self.needsNoHyphen(last) && Self.needsNoHyphen(next))
        return goesOn ? position + 1 : position
    }

    private static func needsNoHyphen(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x3040...0x30FF, 0x3400...0x9FFF, 0xAC00...0xD7A3: true
        default: false
        }
    }

    /// One character can be several units. The match covers all of it.
    private func originalEnd(of unit: Int) -> Int32 {
        var next = unit + 1
        while next < units.count, offsets[next] == offsets[unit] { next += 1 }
        return offsets[next]
    }
}
