import Foundation
import StorageCore

/// Finding files by their names and by the text in them.
extension Library {
    /// Nobody reads a longer list. One more word is quicker.
    static let maximumHits = 200
    private static let reportInterval = Duration.seconds(1)

    public func search(for text: String, in folder: FilePath?) -> AsyncThrowingStream<SearchResults, any Error> {
        let query = SearchQuery(text)
        let (stream, continuation) = AsyncThrowingStream.makeStream(
            of: SearchResults.self, bufferingPolicy: .bufferingNewest(1)
        )
        let task = Task {
            do {
                try await search(query, in: folder) { continuation.yield($0) }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// What is known already comes first. Then the index is brought up to date, now and after every change.
    private func search(
        _ query: SearchQuery, in folder: FilePath?, send: @Sendable (SearchResults) -> Void
    ) async throws {
        // Listening starts before the first look, so that no change is missed.
        let updates = changes.stream(watching: nil)
        send(try await results(query, in: folder, isComplete: false))
        repeat {
            var lastReport = ContinuousClock.now
            try await indexer.update(folder) {
                guard ContinuousClock.now - lastReport > Self.reportInterval else { return }
                send(try await results(query, in: folder, isComplete: false))
                lastReport = .now
            }
            send(try await results(query, in: folder, isComplete: true))
        } while await updates.first { _ in true } != nil
    }

    private func results(_ query: SearchQuery, in folder: FilePath?, isComplete: Bool) async throws -> SearchResults {
        try await searcher.run { [self] in
            let index = indexer.index
            let matches = try index.matches(query, in: folder, limit: Self.maximumHits + 1)
            let listed = matches.prefix(Self.maximumHits)
            let excerpts = Dictionary(listed.map { ($0.path, $0.excerpt) }) { first, _ in first }
            let gaps = try index.gaps(in: folder)
            return SearchResults(
                hits: try items(at: listed.map(\.path)).map { SearchHit(item: $0, excerpt: excerpts[$0.path] ?? nil) },
                hasMore: matches.count > listed.count, isComplete: isComplete,
                partlyRead: gaps.partlyRead, unread: isComplete ? gaps.unread : 0
            )
        }
    }
}
