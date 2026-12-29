import Foundation
import StorageCore
import TextCore

/// Finding files by their names and by the text in them.
extension Library {
    /// Nobody reads a longer list. One more word is quicker.
    static let maximumHits = 200
    /// So many files are looked at to find those that fit the filter.
    private static let maximumMatches = 10_000
    private static let reportInterval = Duration.seconds(1)

    public func search(
        for text: String, in folder: FilePath?, filter: FileFilter
    ) -> AsyncThrowingStream<SearchResults, any Error> {
        let search = Search(query: SearchQuery(text), folder: folder, filter: filter)
        let (stream, continuation) = AsyncThrowingStream.makeStream(
            of: SearchResults.self, bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task {
            do {
                // Listening starts before the first look, so that no change is missed.
                try await changes.whileListening { changes in
                    var changes = changes.makeAsyncIterator()
                    repeat { try await run(search) { continuation.yield($0) } } while await changes.next() != nil
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// What is known already comes first. Then the index is brought up to date.
    private func run(_ search: Search, send: @Sendable (SearchResults) -> Void) async throws {
        send(try await results(of: search, isComplete: false))
        var lastReport = ContinuousClock.now, pause = Self.reportInterval
        try await indexer.update(search.folder) {
            let start = ContinuousClock.now
            guard start - lastReport > pause else { return }
            send(try await results(of: search, isComplete: false))
            lastReport = .now
            // Short words have to be looked for in every text. Reading must not wait for that most of the time.
            pause = max(Self.reportInterval, (lastReport - start) * 4)
        }
        send(try await results(of: search, isComplete: true))
    }

    private func results(of search: Search, isComplete: Bool) async throws -> SearchResults {
        try await searcher.run { [self] in
            let index = indexer.index
            let matches = try index.matches(search.query, in: search.folder, limit: Self.maximumMatches)
            var found: [(item: FileItem, match: SearchIndex.Match)] = []
            var next = 0
            while next < matches.count, found.count <= Self.maximumHits {
                try Task.checkCancellation()
                let batch = matches[next..<min(next + Self.maximumHits, matches.count)]
                next = batch.endIndex
                let known = Dictionary(batch.map { ($0.path, $0) }) { first, _ in first }
                for item in search.filter.matching(try items(at: batch.map(\.path))) {
                    if let match = known[item.path] { found.append((item, match)) }
                }
            }
            let gaps = try index.gaps(in: search.folder)
            return SearchResults(
                hits: try found.prefix(Self.maximumHits).map { item, match in
                    SearchHit(item: item, excerpt: try index.excerpt(of: match, search.query))
                },
                hasMore: found.count > Self.maximumHits || matches.count == Self.maximumMatches,
                isComplete: isComplete, partlyRead: gaps.partlyRead, unread: isComplete ? gaps.unread : 0
            )
        }
    }
}

private struct Search {
    let query: SearchQuery
    /// Nil for everything the user can see.
    let folder: FilePath?
    let filter: FileFilter
}
