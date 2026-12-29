import Observation
import PDFCore
import TextCore

/// Finds words in one PDF file and goes from one place to the next.
@MainActor
@Observable
final class PDFSearch {
    static let limit = 500
    /// Pages that are searched before the list on the screen grows.
    private static let step = 20

    var text = ""
    private(set) var hits: [PDFHit] = []
    /// The place that the screen shows.
    private(set) var current: PDFHit?
    private(set) var isRunning = false
    /// Whether all pages were searched without finding anything.
    private(set) var hasFoundNothing = false
    /// Whether the list ends before the file does.
    private(set) var hasMore = false

    /// Someone who is still typing does not want results for half a word.
    @ObservationIgnored private let pause: Duration

    init(pause: Duration = .milliseconds(250)) {
        self.pause = pause
    }

    /// Runs until everything is found or the task is cancelled. Shows the first place from `page` on.
    func run(in file: any PDFFile, pageCount: Int, from page: Int) async {
        hits = []
        current = nil
        hasFoundNothing = false
        hasMore = false
        let phrase = SearchableText.Phrase(text)
        isRunning = !phrase.isEmpty
        if phrase.isEmpty { return }
        try? await Task.sleep(for: pause)

        for start in stride(from: 0, to: pageCount, by: Self.step) {
            if Task.isCancelled { return }
            let pages = start..<min(start + Self.step, pageCount)
            // One more than the list can hold, to know whether there are more.
            let found = await file.hits(of: phrase, on: pages, limit: Self.limit + 1 - hits.count)
            if Task.isCancelled { return }
            hasMore = hits.count + found.count > Self.limit
            hits += found.prefix(Self.limit - hits.count)
            if current == nil { current = hits.first { $0.page >= page } }
            if hasMore { break }
        }
        current = current ?? hits.first
        hasFoundNothing = hits.isEmpty
        isRunning = false
    }

    func show(_ hit: PDFHit) { current = hit }

    /// After the last place comes the first one again.
    func move(by step: Int) {
        guard !hits.isEmpty else { return }
        guard let index = position else { return current = hits.first }
        current = hits[(index + step + hits.count) % hits.count]
    }

    var position: Int? { hits.firstIndex { $0.id == current?.id } }
}
