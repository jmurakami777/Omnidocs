import Foundation
import WordCore

/// A comment with the words that it is about.
struct WordNote: Equatable, Identifiable {
    let comment: WordComment
    /// Nil when the page does not show them, for example those of a footnote.
    let words: String?

    var id: Int { comment.id }
}

enum WordCommentError: LocalizedError {
    case noWords

    var errorDescription: String? { "Select the words first that you want to say something about." }
}

extension WordModel {
    /// In the order of the text.
    func notes() async -> [WordNote] {
        let known = Dictionary(comments.map { ($0.id, $0) }) { first, _ in first }
        let words = await ask { try await $0.commentedWords() } ?? []
        let shown = words.compactMap { words in known[words.id].map { WordNote(comment: $0, words: words.text) } }
        // Whoever deletes the words deletes the comment, too. Others never had any.
        let others = comments.filter { comment in
            word?.comments.contains { $0.id == comment.id } == true && !commented.contains(comment.id)
                && !deleted.contains(comment.id) && !words.contains { $0.id == comment.id }
        }
        return shown + others.map { WordNote(comment: $0, words: nil) }
    }

    /// About the selected words, or about the one at the cursor.
    func addComment(_ text: String) async {
        // A header or a footer cannot have any.
        guard story == .body else { return }
        let id = (comments.map(\.id).max() ?? 0) + 1
        let isDone = await ask { page in
            guard try await page.run(.addComment(id)) else { throw WordCommentError.noWords }
            return true
        }
        if isDone == nil { return }
        comments.append(WordComment(id: id, author: preferences.author, date: .now, text: text))
        file.noteChange()
    }

    func change(_ comment: WordComment, to text: String) {
        comments = comments.map { old in
            guard old.id == comment.id, old.text != text else { return old }
            file.noteChange()
            var new = old
            new.text = text
            return new
        }
    }

    func delete(_ comment: WordComment) async {
        guard story == .body else { return }
        await run(.removeComment(comment.id))
        deleted.insert(comment.id)
        file.noteChange()
    }
}
