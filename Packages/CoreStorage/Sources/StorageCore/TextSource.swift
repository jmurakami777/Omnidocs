import Foundation
import TextCore

/// Gets the text out of one kind of file, for the search. Every document format brings its own.
public protocol TextSource: Sendable {
    /// In lower case, without the dot.
    var fileExtensions: Set<String> { get }
    /// Goes up when more text is found than before. Then all files are read again.
    var version: Int { get }
    /// Nil when the file holds no text.
    func text(of file: URL) throws -> FileText?
}

extension TextSource {
    public var version: Int { 1 }
}

public struct FileText: Equatable, Sendable {
    public let content: String
    /// False when the file is so large that only its beginning was read.
    public let isComplete: Bool

    public init(_ content: String, isComplete: Bool = true) {
        self.content = content
        self.isComplete = isComplete
    }
}

/// Files that are text and nothing else.
public struct PlainTextSource: TextSource {
    public let fileExtensions: Set<String> = ["txt", "csv", "tsv", "md", "log", "json", "xml", "yml", "yaml"]
    private let limit: Int

    /// - Parameter limit: in bytes. Two million are about a thousand pages.
    public init(limit: Int = 2_000_000) {
        self.limit = limit
    }

    public func text(of file: URL) throws -> FileText? {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        return PlainText.decode(data.prefix(limit)).map { FileText($0, isComplete: data.count <= limit) }
    }
}
