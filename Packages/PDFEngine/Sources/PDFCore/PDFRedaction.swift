import Foundation
import TextCore

/// A page that is going to be only a picture, because something was removed from it for good.
public struct PDFCoveredPage: Sendable {
    /// Of the whole page, with black areas in it.
    public let image: Data
    /// What can still be found and copied.
    public let words: [PDFWord]
    /// What must not be found on this page any more.
    public let covered: [String]

    public init(image: Data, words: [PDFWord], covered: [String]) {
        self.image = image
        self.words = words
        self.covered = covered
    }
}

/// A text in a file that is not drawn on a page, such as a title or a comment.
public struct PDFSideText: Hashable, Sendable {
    /// What the PDF standard calls the entry in which it stands.
    public let key: String
    public let text: String

    public init(key: String, text: String) {
        self.key = key
        self.text = text
    }

    /// In words for the user.
    public var place: String {
        switch key {
        case "Title", "Author", "Subject", "Keywords", "Creator", "Producer", "Metadata":
            "the information about the document"
        case "Bookmark": "the table of contents"
        case "Contents", "RC", "Subj": "a comment"
        case "V", "DV", "Opt", "TU", "T": "a form or the name of an author"
        case "F", "UF", "Desc", "Names": "the name of an attached file"
        case "URI": "a link"
        default: "a hidden part of the file"
        }
    }
}

/// A word that was removed from one place, but still stands somewhere else in the file.
public struct PDFLeftover: Hashable, Sendable {
    public let word: String
    /// Counted from 0.
    public let pages: [Int]
    public let places: [String]

    public init(word: String, pages: [Int], places: [String]) {
        self.word = word
        self.pages = pages
        self.places = places
    }

    /// - Parameters:
    ///   - removed: texts, which are taken apart into words.
    ///   - pages: the text of every page of the new file.
    public static func all(_ removed: [String], pages: [String], sideTexts: [PDFSideText]) -> [PDFLeftover] {
        let texts = pages.map(words), side = sideTexts.map { (words(of: $0.text), $0.place) }
        var seen: Set<String> = []
        return removed.flatMap(parts).compactMap { word in
            let folded = SearchText.folded(word)
            guard isTelling(word), seen.insert(folded).inserted else { return nil }
            // Turkmen, Russian and Korean words get endings, so a word that only begins like this one counts, too.
            let found = texts.indices.filter { texts[$0].contains { $0.hasPrefix(folded) } }
            let places = Set(side.filter { $0.0.contains { $0.hasPrefix(folded) } }.map(\.1)).sorted()
            return found.isEmpty && places.isEmpty ? nil : PDFLeftover(word: word, pages: found, places: places)
        }
    }

    /// Short words stand everywhere, and nobody wants to hide them. Names and numbers are different.
    private static func isTelling(_ word: String) -> Bool {
        if word.unicodeScalars.contains(where: { (0x3040...0xD7A3).contains($0.value) }) { return word.count >= 2 }
        let isSpecial = word.contains(where: \.isNumber) || word.first?.isUppercase == true
        return word.count >= (isSpecial ? 3 : 5)
    }

    private static func words(of text: String) -> Set<String> { Set(parts(of: text).map(SearchText.folded)) }

    /// Everything between the signs. "a-b" are two words, but "3.5" and an e-mail address are what they are.
    private static func parts(of text: String) -> [String] {
        text.split { $0.isWhitespace || "()[]{}<>\"'«»„“”‘’,;:!?/\\|=-–—".contains($0) }
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }
    }
}

extension PDFLeftover {
    /// Such as "Öwezow" on pages 3 and 5, and in a comment.
    public func text(pageTitle: (Int) -> String) -> String {
        let names = pages.prefix(5).map(pageTitle) + (pages.count > 5 ? ["others"] : [])
        let onPages = names.isEmpty ? [] : ["on page\(names.count > 1 ? "s" : "") " + names.joined(separator: ", ")]
        return "\"\(word)\" " + (onPages + places.map { "in \($0)" }).joined(separator: " and ")
    }
}
