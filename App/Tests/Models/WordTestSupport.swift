import Foundation
@testable import OmniDocs
import StorageCore
import Testing
import WordCore

/// Stands in for the web page. It knows its text only as a list of paragraphs.
@MainActor
final class TestWordPage: WordEditing {
    /// Just enough of what `WordFile.page` writes.
    struct Block: Codable {
        struct Words: Codable {
            var type = "text"
            var text: String?
        }

        struct Attributes: Codable { var source: Int? }

        var same: Int?
        var type: String?
        var attrs: Attributes?
        var content: [Words]?
    }

    private struct Text: Codable { var blocks: [Block] }

    var onEvent: (@MainActor (WordPageEvent) -> Void)?
    var pictures: WordPictureSource = { _ in nil }
    var words: [WordCommentedWords] = []
    var found = WordFound()
    /// Whether a command finds something to do.
    var isUseful = true
    /// Stops at the next question, as if iOS had taken its memory.
    var error: WordPageError?
    /// What happens once, right after the next answer about the text.
    var afterAnswer: (() throws -> Void)?
    /// What happens once, while the next answer about the text is on its way.
    var whileAnswering: (@MainActor () async -> Void)?
    /// What happens once, while the next text is on its way.
    var whileOpening: (() throws -> Void)?

    private(set) var blocks: [Block] = []
    private(set) var opened: [Data?] = []
    private(set) var commands: [WordCommand] = []
    private(set) var isPaper: Bool?

    private func check() throws { if let error { throw error } }

    private func encoded(_ blocks: [Block]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(Text(blocks: blocks))
    }

    func open(_ page: Data, changed: Data?) async throws -> Data {
        try check()
        let next = whileOpening
        whileOpening = nil
        try next?()
        opened.append(changed)
        // What does not come from the file is always sent as a whole.
        let original = try JSONDecoder().decode(Text.self, from: page).blocks.map { block in
            block.attrs?.source.map { Block(same: $0) } ?? block
        }
        blocks = try changed.map { try JSONDecoder().decode(Text.self, from: $0).blocks } ?? original
        return try encoded(original)
    }

    func text() async throws -> Data {
        try check()
        let answer = try encoded(blocks), next = afterAnswer
        afterAnswer = nil
        try next?()
        let other = whileAnswering
        whileAnswering = nil
        await other?()
        return answer
    }

    /// The user writes a paragraph at the end. The app hears about it a moment later.
    func write(_ text: String, isKnown: Bool = true) throws {
        blocks.append(Block(type: "paragraph", content: [Block.Words(text: text)]))
        if isKnown { onEvent?(.text(try encoded(blocks))) }
    }

    func undo() { blocks.removeLast() }

    func stop() {
        error = .stopped
        onEvent?(.stopped(nil))
    }

    func plainText() async throws -> String {
        try check()
        return blocks.flatMap { $0.content ?? [] }.compactMap(\.text).joined(separator: "\n")
    }

    func count() async throws -> WordCount { WordCount(all: WordCount.Numbers(words: blocks.count)) }

    func run(_ command: WordCommand) async throws -> Bool {
        try check()
        commands.append(command)
        return isUseful
    }

    func find(_ query: String, _ options: WordFindOptions) async throws -> WordFound {
        query.isEmpty ? WordFound() : found
    }

    func moveFound(_ direction: Int) async throws -> WordFound {
        guard found.count > 0 else { return WordFound(count: 0, current: -1) }
        found.current = ((found.current ?? 0) + direction + found.count) % found.count
        return found
    }

    func headings() async throws -> [WordHeading] { [] }
    func go(to heading: WordHeading) async throws {}
    func commentedWords() async throws -> [WordCommentedWords] { words }
    func setPaper(_ isPaper: Bool) async throws { self.isPaper = isPaper }
}

@MainActor
extension TestLibrary {
    /// Writes a small Word file.
    func word(_ name: String, _ text: String, comments: [WordComment] = []) throws {
        try file(name)
        let url = folder.url.appendingPathComponent("Documents/\(name)")
        try FileManager.default.removeItem(at: url)
        var edits = WordEdits(), style = WordTextStyle()
        style.comments = comments.map(\.id)
        edits.body = [.paragraph(WordParagraph(inlines: [.text(text, style)]))]
        edits.comments = comments
        try WordFile().write(edits, to: url)
    }

    /// The file as it is on the disk now.
    func word(_ name: String) throws -> WordFile {
        try WordFile(folder.url.appendingPathComponent("Documents/\(name)"))
    }

    func wordModel(_ name: String) throws -> WordModel {
        let path = FilePath(.workspace, string: name)
        let store = try #require(UserDefaults(suiteName: "Tests-\(UUID().uuidString)"))
        return WordModel(
            file: DocumentFile(
                path: path, folder: path.parent ?? FilePath(), library: library, jobs: JobCenter(),
                questions: Prompt(pause: .zero)
            ),
            preferences: WordPreferences(store: store)
        )
    }
}

extension WordFile {
    /// Whether somebody can read this in the body, or in a header or footer.
    func shows(_ text: String, margin: Int? = nil) throws -> Bool {
        String(decoding: try page(margin: margin), as: UTF8.self).contains(text)
    }
}

/// Writes what it has got instead of printing it.
final class TestWordPrinter: WordPrinting {
    var error: CocoaError?

    func text(of file: WordFile) async throws -> String {
        if let error { throw error }
        return String(decoding: try file.page(), as: UTF8.self)
    }

    func printPDF(
        of file: WordFile, named title: String, to target: URL, _ progress: ProgressHandler
    ) async throws {
        try Data(try await (title + "\n" + text(of: file)).utf8).write(to: target)
    }
}
