import Foundation
import Synchronization
import WordCore

/// The pictures of a text by their names: those of the file, and those that the user has added. The page does not ask
/// for them on the main thread.
final class WordPictures: Sendable {
    private struct Content {
        var word: WordFile?
        var added: [String: WordEdits.Media] = [:]
    }

    private let content = Mutex(Content())

    var added: [String: WordEdits.Media] { content.withLock { $0.added } }

    func open(_ word: WordFile) { content.withLock { $0.word = word } }

    /// - Returns: the name for the page.
    func add(_ picture: WordEdits.Media) -> String {
        content.withLock { content in
            let name = "new-\(content.added.count + 1)"
            content.added[name] = picture
            return name
        }
    }

    func picture(_ name: String) -> WordPictureData? {
        let (word, added) = content.withLock { ($0.word, $0.added[name]) }
        if let added { return WordPictureData(data: added.data, type: "image/" + added.kind) }
        return word?.media(name).map { WordPictureData(data: $0.data, type: $0.type) }
    }
}
