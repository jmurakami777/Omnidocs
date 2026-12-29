import Foundation

public enum SearchText {
    /// What does not matter in a comparison: case, accents and full-width letters.
    static let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// The form in which texts are compared, so "turkmence" finds "Türkmençe". Index and query must both go
    /// through this function.
    public static func folded(_ text: String) -> String {
        text.folding(options: options, locale: nil).precomposedStringWithCanonicalMapping
    }
}

/// What the user typed into a search field. All words have to be found, in any order. Parts of words count.
public struct SearchQuery: Equatable, Sendable {
    /// Nobody types more. A pasted page of text must not become a question that takes minutes.
    private static let limit = 20

    /// In the form in which texts are compared.
    public let words: [String]

    public init(_ typed: String) {
        words = SearchText.folded(typed).split(whereSeparator: \.isWhitespace).prefix(Self.limit).map(String.init)
    }

    public var isEmpty: Bool { words.isEmpty }

    /// Whether the name alone contains all words.
    public func fits(_ name: String) -> Bool {
        let name = SearchText.folded(name)
        return words.allSatisfy { name.contains($0) }
    }
}
