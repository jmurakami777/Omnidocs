import TextCore

/// A file that was found by its name or by the text in it.
public struct SearchHit: Equatable, Sendable {
    public let item: FileItem
    /// Where the words are in the text. Nil when the name was enough.
    public let excerpt: Excerpt?

    public init(item: FileItem, excerpt: Excerpt? = nil) {
        self.item = item
        self.excerpt = excerpt
    }
}

public struct SearchResults: Equatable, Sendable {
    /// First the files where the name was enough, then the newest.
    public let hits: [SearchHit]
    /// Whether more files fit than are listed.
    public let hasMore: Bool
    /// False while new and changed files are still being read.
    public let isComplete: Bool
    /// Files so large that only their beginning was searched.
    public let partlyRead: Int
    /// Files whose text was not searched, because there is no room to remember it.
    public let unread: Int

    public init(
        hits: [SearchHit] = [], hasMore: Bool = false, isComplete: Bool = false, partlyRead: Int = 0, unread: Int = 0
    ) {
        self.hits = hits
        self.hasMore = hasMore
        self.isComplete = isComplete
        self.partlyRead = partlyRead
        self.unread = unread
    }
}
