import Foundation

/// iOS forgets which outside folders the app may open as soon as it quits. A bookmark brings the permission back.
enum Bookmark {
    #if canImport(Darwin)
    static func create(for url: URL) throws -> Data {
        try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    static func resolve(_ data: Data) throws -> (url: URL, isStale: Bool) {
        var isStale = false
        let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
        return (url, isStale)
    }
    #else
    // Plain paths. Only the tests run outside Apple systems.
    static func create(for url: URL) throws -> Data { Data(url.path.utf8) }
    static func resolve(_ data: Data) throws -> (url: URL, isStale: Bool) {
        (URL(fileURLWithPath: String(decoding: data, as: UTF8.self)), false)
    }
    #endif
}

extension URL {
    #if !canImport(Darwin)
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
    #endif

    /// Asks iOS for access while `work` runs. Files that need no permission are fine too.
    func withAccess<Value>(_ work: () throws -> Value) rethrows -> Value {
        let isGranted = startAccessingSecurityScopedResource()
        defer { if isGranted { stopAccessingSecurityScopedResource() } }
        return try work()
    }

    /// The system writes the same place with and without "/private" in front.
    func isSameFile(as other: URL) -> Bool {
        resolvingSymlinksInPath().pathComponents == other.resolvingSymlinksInPath().pathComponents
    }

    /// On any level below `folder`.
    func isInside(_ folder: URL) -> Bool {
        let own = resolvingSymlinksInPath().pathComponents
        let outer = folder.resolvingSymlinksInPath().pathComponents
        return own.count > outer.count && own.starts(with: outer)
    }
}
