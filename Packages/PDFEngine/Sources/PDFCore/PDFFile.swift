import Foundation
import TextCore

/// Opens PDF files. Every method blocks no screen, however large the file is.
public protocol PDFTools: Sendable {
    /// Throws `PDFError.passwordRequired` or `.wrongPassword` for a protected file.
    func open(_ file: URL, password: String?) async throws -> any PDFFile
    /// In which languages text can be recognized in a picture, such as "ko-KR". The best ones come first.
    var recognitionLanguages: [String] { get }
}

/// One open PDF file. Pages are counted from 0.
public protocol PDFFile: Sendable {
    func info() async -> PDFInfo
    /// Where the phrase stands on these pages, from the top of the first to the end of the last one.
    func hits(of phrase: SearchableText.Phrase, on pages: Range<Int>, limit: Int) async -> [PDFHit]
    /// What can be copied from a page. Nothing for a scanned one.
    func text(of page: Int) async -> String
    /// The page as a picture in which these areas are black, and the words beside them.
    func covering(_ areas: [PDFArea], on page: Int) async throws -> PDFCoveredPage
    /// The page as people see it, as a file of its own.
    /// - Parameter resolution: in points for each inch.
    func picture(of page: Int, as format: PDFPictureFormat, resolution: Double) async throws -> Data
    /// What stands in the picture of a page, in the languages with these names, or in any if there are none.
    func recognizedWords(on page: Int, languages: [String]) async throws -> [PDFWord]
}

public enum PDFPictureFormat: String, Sendable { case png, jpeg }

/// What the screen shows around the pages.
public struct PDFInfo: Equatable, Sendable {
    public let pageCount: Int
    /// What the author calls the pages, such as "iv". Nil when they are simply numbered.
    public let labels: [String]?
    public let contents: [PDFEntry]
    /// What the password that was used allows.
    public let permissions: PDFPermissions

    public init(
        pageCount: Int, labels: [String]? = nil, contents: [PDFEntry] = [], permissions: PDFPermissions = .all
    ) {
        self.pageCount = pageCount
        self.labels = labels == (1...max(1, pageCount)).map(String.init) ? nil : labels
        self.contents = contents
        self.permissions = permissions
    }

    /// The name of a page, as people would say it.
    public func title(of page: Int) -> String {
        guard let labels, labels.indices.contains(page), !labels[page].isEmpty else { return String(page + 1) }
        return labels[page]
    }

    /// The page that somebody means with a number or a name.
    public func page(named typed: String) -> Int? {
        let name = typed.trimmingCharacters(in: .whitespaces)
        if let page = labels?.firstIndex(where: { $0.lowercased() == name.lowercased() }), !name.isEmpty { return page }
        guard let number = Int(name), number >= 1, number <= pageCount else { return nil }
        return number - 1
    }
}

/// One line in the table of contents.
public struct PDFEntry: Identifiable, Equatable, Sendable {
    /// Its place in the whole table.
    public let id: Int
    public let title: String
    /// Nil when the line leads nowhere, or out of the file.
    public let page: Int?
    /// Nil when there are none, because lists on the screen want it so.
    public let children: [PDFEntry]?

    public init(id: Int, title: String, page: Int?, children: [PDFEntry] = []) {
        self.id = id
        self.title = title
        self.page = page
        self.children = children.isEmpty ? nil : children
    }
}

/// One place where the searched words stand.
public struct PDFHit: Identifiable, Hashable, Sendable {
    public struct ID: Hashable, Sendable {
        public let page: Int
        /// In the text of the page, in UTF-16.
        public let range: Range<Int>
    }

    public let id: ID
    public let excerpt: Excerpt

    public var page: Int { id.page }

    public init(page: Int, range: Range<Int>, excerpt: Excerpt) {
        id = ID(page: page, range: range)
        self.excerpt = excerpt
    }

    /// All places on one page.
    public static func hits(
        of phrase: SearchableText.Phrase, in text: SearchableText, original: String, page: Int, limit: Int
    ) -> [PDFHit] {
        text.ranges(of: phrase, limit: limit).map {
            PDFHit(page: page, range: $0, excerpt: Excerpt(of: original, around: $0))
        }
    }
}

/// What the reader remembers about a file.
public struct PDFMemory: Codable, Equatable, Sendable {
    public struct Bookmark: Codable, Hashable, Identifiable, Sendable {
        public let page: Int
        public let title: String

        public var id: Int { page }

        public init(page: Int, title: String) {
            self.page = page
            self.title = title
        }
    }

    public let page: Int
    /// In the order of the pages.
    public let bookmarks: [Bookmark]

    public init(page: Int = 0, bookmarks: [Bookmark] = []) {
        self.page = page
        self.bookmarks = bookmarks.sorted { $0.page < $1.page }
    }

    /// The file may have fewer pages than before.
    public func limited(to pageCount: Int) -> PDFMemory {
        PDFMemory(page: min(page, max(0, pageCount - 1)), bookmarks: bookmarks.filter { $0.page < pageCount })
    }
}
