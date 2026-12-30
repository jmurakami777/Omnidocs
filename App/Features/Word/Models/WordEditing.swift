import Foundation

/// The page that shows a text and lets the user change it. The rest of the app knows only this, so that something
/// else than a web page could take its place.
@MainActor
protocol WordEditing: AnyObject {
    /// What happens in the page by itself.
    var onEvent: (@MainActor (WordPageEvent) -> Void)? { get set }
    /// Finds the pictures of the text by the names that it uses for them.
    var pictures: WordPictureSource { get set }

    /// - Parameters:
    ///   - page: what `WordFile.page` has written.
    ///   - changed: what the page has sent for the same text. Nil: the text as it is in the file.
    /// - Returns: what it sends for the text as it is in the file.
    @discardableResult
    func open(_ page: Data, changed: Data?) async throws -> Data
    /// The text as it is now, also what was written a moment ago.
    func text() async throws -> Data
    /// Without its look, for other apps.
    func plainText() async throws -> String
    func count() async throws -> WordCount
    /// False when there was nothing to do.
    @discardableResult
    func run(_ command: WordCommand) async throws -> Bool

    /// Marks every place and shows the next one. An empty query ends the search.
    func find(_ query: String, _ options: WordFindOptions) async throws -> WordFound
    /// - Parameter direction: 1 for the next place, -1 for the one before.
    func moveFound(_ direction: Int) async throws -> WordFound

    func headings() async throws -> [WordHeading]
    func go(to heading: WordHeading) async throws
    /// The words that have comments, from top to bottom.
    func commentedWords() async throws -> [WordCommentedWords]

    /// - Parameter isPaper: with the width and the margins of the page, or as wide as the screen.
    func setPaper(_ isPaper: Bool) async throws
}

typealias WordPictureSource = @Sendable (String) async -> WordPictureData?

struct WordPictureData: Equatable, Sendable {
    let data: Data
    /// Such as "image/png".
    let type: String
}

enum WordPageEvent: Equatable, Sendable {
    case selection(WordSelection)
    /// The text as it is now, a moment after a change.
    case text(Data)
    /// The page cannot go on and has to be opened again: iOS needed its memory, or there is a mistake in it.
    case stopped(String?)
}

enum WordPageError: Error, Equatable {
    case stopped
    case failed(String)
}

extension WordPageError: LocalizedError {
    var errorDescription: String? {
        switch self {
        case .stopped: "The view of the text has stopped. Open the file again."
        case .failed(let reason): "The text cannot be shown. (\(reason))"
        }
    }
}

struct WordCount: Equatable, Sendable, Decodable {
    struct Numbers: Equatable, Sendable, Decodable {
        var words = 0
        /// Without spaces.
        var characters = 0
        var withSpaces = 0
        var paragraphs = 0
    }

    var all = Numbers()
    /// Nil when nothing is selected.
    var selected: Numbers?
}

struct WordFindOptions: Equatable, Sendable, Encodable {
    var matchesCase = false
    var wholeWords = false
}

struct WordFound: Equatable, Sendable, Decodable {
    var count = 0
    /// The number of the place that is shown, from 0.
    var current: Int?
}

struct WordHeading: Equatable, Sendable, Decodable, Identifiable {
    let level: Int
    let text: String
    let position: Int

    var id: Int { position }
}

struct WordCommentedWords: Equatable, Sendable, Decodable, Identifiable {
    /// The number of the comment.
    let id: Int
    let text: String
}
