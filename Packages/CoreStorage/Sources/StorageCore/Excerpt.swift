import Foundation

/// The words around the place where something was found.
public struct Excerpt: Hashable, Sendable {
    public struct Piece: Hashable, Sendable {
        public let text: String
        public let isMatch: Bool

        public init(_ text: String, isMatch: Bool = false) {
            self.text = text
            self.isMatch = isMatch
        }
    }

    /// Characters before the first match, and altogether.
    private static let lead = 30, length = 160

    public let pieces: [Piece]

    public var text: String { pieces.map(\.text).joined() }

    /// Nil when the text contains none of the words.
    public init?(of text: String, words: [String]) {
        guard let match = Self.firstMatch(of: words, in: text[...]) else { return nil }
        var start = text.index(match.lowerBound, offsetBy: -Self.lead, limitedBy: text.startIndex) ?? text.startIndex
        if start > text.startIndex, let space = text[start..<match.lowerBound].firstIndex(where: \.isWhitespace) {
            start = text.index(after: space)
        }
        let end = text.index(start, offsetBy: Self.length, limitedBy: text.endIndex) ?? text.endIndex
        let line = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        pieces = Self.pieces(
            of: (start > text.startIndex ? "…" : "") + line + (end < text.endIndex ? "…" : ""), words: words
        )
    }

    private static func pieces(of line: String, words: [String]) -> [Piece] {
        var pieces: [Piece] = []
        var rest = line[...]
        while let match = firstMatch(of: words, in: rest) {
            if match.lowerBound > rest.startIndex { pieces.append(Piece(String(rest[..<match.lowerBound]))) }
            pieces.append(Piece(String(rest[match]), isMatch: true))
            rest = rest[match.upperBound...]
        }
        return rest.isEmpty ? pieces : pieces + [Piece(String(rest))]
    }

    private static func firstMatch(of words: [String], in text: Substring) -> Range<String.Index>? {
        words.compactMap { text.range(of: $0, options: SearchText.options) }
            .filter { !$0.isEmpty }
            .min { $0.lowerBound < $1.lowerBound }
    }
}
