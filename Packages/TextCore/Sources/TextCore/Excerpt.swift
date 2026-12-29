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
        let window = Self.window(around: match.lowerBound, in: text)
        let line = Self.oneLine(text[window])
        pieces = Self.pieces(
            of: (window.lowerBound > text.startIndex ? "…" : "") + line
                + (window.upperBound < text.endIndex ? "…" : ""),
            words: words
        )
    }

    /// - Parameter match: where the words stand, in UTF-16. It must lie inside the text.
    public init(of text: String, around match: Range<Int>) {
        let start = String.Index(utf16Offset: match.lowerBound, in: text)
        let end = String.Index(utf16Offset: match.upperBound, in: text)
        let window = Self.window(around: start, in: text)
        let before = Self.oneLine(text[window.lowerBound..<start], keepsEnd: true)
        let after = Self.oneLine(text[end..<max(end, window.upperBound)], keepsStart: true)
        pieces = [
            Piece((window.lowerBound > text.startIndex ? "…" : "") + before),
            Piece(Self.oneLine(text[start..<end]), isMatch: true),
            Piece(after + (window.upperBound < text.endIndex ? "…" : "")),
        ].filter { !$0.text.isEmpty }
    }

    /// Starts with a whole word a little before the place.
    private static func window(around place: String.Index, in text: String) -> Range<String.Index> {
        var start = text.index(place, offsetBy: -lead, limitedBy: text.startIndex) ?? text.startIndex
        if start > text.startIndex, let space = text[start..<place].firstIndex(where: \.isWhitespace) {
            start = text.index(after: space)
        }
        return start..<(text.index(start, offsetBy: length, limitedBy: text.endIndex) ?? text.endIndex)
    }

    private static func oneLine(_ text: Substring, keepsStart: Bool = false, keepsEnd: Bool = false) -> String {
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let start = keepsStart && text.first?.isWhitespace == true ? " " : ""
        let end = keepsEnd && text.last?.isWhitespace == true && !words.isEmpty ? " " : ""
        return start + words + end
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
