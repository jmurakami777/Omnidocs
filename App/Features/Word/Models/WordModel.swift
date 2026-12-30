import Foundation
import Observation
import WordCore

/// A Word file on the screen. It knows what is in the file and what the user has changed since then. The page shows
/// one of its texts at a time.
@MainActor
@Observable
final class WordModel {
    enum Phase: Equatable {
        case opening, ready
        case failed(String)
    }

    /// The body is one text, and so is each header and footer.
    enum Story: Hashable, Sendable {
        case body
        case margin(Int)

        var margin: Int? { if case .margin(let id) = self { id } else { nil } }
    }

    /// The page may stop so many times within this time. After that, only the user starts it again.
    static let stopLimit = 3, stopTime = Duration.seconds(60)

    let file: DocumentFile
    let preferences: WordPreferences
    let pictures = WordPictures()
    private(set) var phase = Phase.opening
    /// The file as it was opened.
    private(set) var word: WordFile?
    /// The one that the page shows.
    private(set) var story = Story.body
    private(set) var selection = WordSelection()
    /// All that there ever were. With "Undo", those come back whose words the user has deleted.
    var comments: [WordComment] = []
    var search = WordSearch()

    @ObservationIgnored private(set) weak var page: (any WordEditing)?
    /// The changed texts as the page has sent them.
    @ObservationIgnored private var texts: [Story: Data] = [:]
    /// What the page sends for its text as long as nobody has changed it.
    @ObservationIgnored private var unchanged = Data()
    /// The file is always written from this copy, so it has to stay.
    @ObservationIgnored private var copy: TemporaryCopy?

    /// The comments that had words when the file was opened.
    @ObservationIgnored private(set) var commented: Set<Int> = []
    /// The comments that the user has deleted.
    @ObservationIgnored var deleted: Set<Int> = []

    @ObservationIgnored private var openings = 0
    @ObservationIgnored private var stops: [ContinuousClock.Instant] = []
    /// Whether it waits until the user comes back.
    @ObservationIgnored private var isStopped = false
    /// False in the background, where iOS soon takes the memory of the page away.
    @ObservationIgnored var isActive = true {
        didSet { if isActive, isStopped { restart() } }
    }

    init(file: DocumentFile, preferences: WordPreferences) {
        self.file = file
        self.preferences = preferences
        file.source = self
    }

    // MARK: Opening

    /// Also tries again what did not work. Nothing gets lost that the user has changed.
    /// - Parameter left: the text that the page has shown until now.
    func open(in page: any WordEditing, leaving left: Story? = nil) async {
        self.page = page
        phase = .opening
        isStopped = false
        openings += 1
        let number = openings
        do {
            let word = try await opened()
            page.onEvent = { [weak self] in self?.receive($0) }
            page.pictures = { [pictures] in pictures.picture($0) }
            try await show(word, in: page, leaving: left)
            if number == openings { phase = .ready }
        } catch {
            // Otherwise the next attempt has already begun.
            if number == openings { phase = .failed(error.localizedDescription) }
        }
    }

    /// Read only once, because everything that the page sends refers to it.
    private func opened() async throws -> WordFile {
        if let word { return word }
        let copy = try await file.makeCopy(), url = try copy.file()
        let word = try await file.jobs.run("Opening \"\(file.name)\"") { _ in try WordFile(url) }
        (self.copy, self.word, comments) = (copy, word, word.comments)
        pictures.open(word)
        if word.recordsChanges {
            file.say("""
                This file is set to record who has changed what. OmniDocs keeps the changes that are recorded already, \
                but does not record yours.
                """)
        }
        return word
    }

    private func show(_ word: WordFile, in page: any WordEditing, leaving left: Story?) async throws {
        let margin = story.margin
        let text = try await file.jobs.run("Opening \"\(file.name)\"") { _ in try word.page(margin: margin) }
        // The user may have gone on writing until this moment.
        if let left, let last = try? await page.text() { take(last, of: left) }
        unchanged = try await page.open(text, changed: texts[story])
        try await page.setPaper(preferences.isPaper)
        if story == .body, commented.isEmpty, !word.comments.isEmpty {
            commented = Set(try await page.commentedWords().map(\.id))
        }
    }

    /// Goes to a header or footer, or back to the body.
    func show(_ story: Story) async {
        guard let page, phase == .ready, story != self.story else { return }
        await catchUp()
        // Somebody else may have been faster.
        guard phase == .ready, story != self.story else { return }
        let left = self.story
        self.story = story
        selection = WordSelection()
        search = WordSearch()
        await open(in: page, leaving: left)
    }

    func setPaper(_ isPaper: Bool) async {
        preferences.isPaper = isPaper
        await ask { try await $0.setPaper(isPaper) }
    }

    // MARK: What the page tells

    private func receive(_ event: WordPageEvent) {
        switch event {
        case .selection(let selection): self.selection = selection
        // While another text comes, this is still about the old one, which has been asked for its last words.
        case .text(let text): if phase == .ready { take(text, of: story) }
        case .stopped: stop()
        }
    }

    private func take(_ text: Data, of story: Story) {
        let changed = text == unchanged ? nil : text
        if changed == texts[story] { return }
        texts[story] = changed
        file.noteChange()
    }

    private func stop() {
        isStopped = true
        let now = ContinuousClock.now
        stops = stops.filter { now - $0 < Self.stopTime } + [now]
        if stops.count > Self.stopLimit {
            isStopped = false
            openings += 1
            phase = .failed("""
                The view of the text has stopped several times. Your changes are still there. You can try again, or \
                close the file to save them.
                """)
            return
        }
        phase = .opening
        if isActive { restart() }
    }

    private func restart() {
        guard let page else { return }
        if texts[story] != nil {
            file.say("The view of the text had to start again. Please check the last words that you have written.")
        }
        Task { await open(in: page) }
    }

    // MARK: Asking the page

    /// Shows why something did not work.
    @discardableResult
    func ask<Answer>(_ question: @MainActor (any WordEditing) async throws -> Answer) async -> Answer? {
        guard let page, phase == .ready else { return nil }
        return await file.attempt { try await question(page) }
    }

    @discardableResult
    func run(_ command: WordCommand) async -> Bool { await ask { try await $0.run(command) } ?? false }
}

// MARK: Saving

extension WordModel: DocumentSource {
    func catchUp() async {
        // While the page answers, the user can go to a header.
        let story = story
        guard let page, phase == .ready, let text = try? await page.text() else { return }
        take(text, of: story)
        if story == .body, !deleted.isEmpty, let words = try? await page.commentedWords() {
            // "Undo" has brought them back.
            deleted.subtract(words.map(\.id))
        }
    }

    func writer() -> DocumentFile.Writer? {
        guard let word, let copy else { return nil }
        let texts = texts, media = pictures.added, author = preferences.author
        let comments = comments.filter { !deleted.contains($0.id) }
        return { target in
            // Everything that is unchanged comes from there.
            defer { withExtendedLifetime(copy) {} }
            var edits = WordEdits()
            for (story, text) in texts {
                let blocks = try WordFile.blocks(fromPage: text)
                if let margin = story.margin { edits.margins[margin] = blocks } else { edits.body = blocks }
            }
            edits.comments = comments == word.comments ? nil : comments
            edits.media = media
            edits.author = author
            if edits.isEmpty {
                try FileManager.default.copyItem(at: copy.file(), to: target)
            } else {
                try word.write(edits, to: target)
            }
        }
    }
}
