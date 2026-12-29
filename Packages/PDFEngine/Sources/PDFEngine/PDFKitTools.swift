#if canImport(UIKit)
import Dispatch
import PDFCore
import PDFKit
import TextCore
import UIKit

/// PDF files as iOS reads them.
public struct PDFKitTools: PDFTools {
    public init() {}

    public func open(_ file: URL, password: String?) async throws -> any PDFFile {
        let worker = PDFWorker()
        try await worker.open(file, password: password)
        return worker
    }
}

/// A PDF file that can also be drawn.
public protocol PDFDrawing: PDFFile {
    /// Not larger than `size`. Nil for a page that does not exist.
    func thumbnail(of page: Int, size: CGSize) async -> UIImage?
}

/// Reads one file on a thread of its own. The screen has a document of its own, because PDFKit does not allow
/// two threads in the same one.
actor PDFWorker: PDFDrawing {
    /// In UTF-16. Long books are read again instead of filling the memory.
    private static let maximumRemembered = 3_000_000

    private let queue = DispatchSerialQueue(label: "com.omnidocs.pdf", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var document = PDFDocument()
    private var texts: [Int: PageText] = [:]
    private var remembered = 0

    private struct PageText {
        let original: String
        let searchable: SearchableText
    }

    func open(_ file: URL, password: String?) throws {
        document = try PDFDocument.open(file, password: password)
    }

    func info() -> PDFInfo {
        PDFInfo(
            pageCount: document.pageCount,
            labels: (0..<document.pageCount).map { document.page(at: $0)?.label ?? "" },
            contents: PDFContents(document).entries,
            permissions: document.permissions
        )
    }

    func hits(of phrase: SearchableText.Phrase, on pages: Range<Int>, limit: Int) -> [PDFHit] {
        var hits: [PDFHit] = []
        for page in pages {
            if Task.isCancelled || hits.count >= limit { break }
            autoreleasepool {
                let text = text(of: page)
                hits += PDFHit.hits(
                    of: phrase, in: text.searchable, original: text.original, page: page, limit: limit - hits.count
                )
            }
        }
        return hits
    }

    private func text(of page: Int) -> PageText {
        if let text = texts[page] { return text }
        let original = document.page(at: page)?.string ?? ""
        let text = PageText(original: original, searchable: SearchableText(original))
        remembered += original.utf16.count
        if remembered <= Self.maximumRemembered { texts[page] = text }
        return text
    }

    func thumbnail(of page: Int, size: CGSize) -> UIImage? {
        document.page(at: page)?.thumbnail(of: size, for: .cropBox)
    }
}

extension PDFDocument {
    /// A document for the screen. It is read somewhere else and handed over.
    public static func load(_ file: URL, password: String?) async throws -> sending PDFDocument {
        try open(file, password: password)
    }

    static func open(_ file: URL, password: String?) throws -> PDFDocument {
        guard let document = PDFDocument(url: file) else { throw PDFError.damaged }
        if let password, document.isEncrypted {
            for form in PDFPassword.forms(of: password) where document.unlock(withPassword: form) { break }
        }
        if document.isLocked { throw password == nil ? PDFError.passwordRequired : .wrongPassword }
        return document
    }

    /// What the password that was used allows.
    var permissions: PDFPermissions {
        if !isEncrypted || permissionsStatus == .owner { return .all }
        let rights: [(Bool, PDFPermissions)] = [
            (allowsPrinting, [.printing, .printingInHighQuality]), (allowsDocumentChanges, .editing),
            (allowsCopying, .copying), (allowsCommenting, .commenting), (allowsFormFieldEntry, .fillingForms),
            (allowsDocumentAssembly, .arrangingPages),
        ]
        return rights.reduce(into: []) { if $1.0 { $0.formUnion($1.1) } }
    }
}

/// The table of contents.
private struct PDFContents {
    /// A damaged file can lead in circles.
    private static let maximumDepth = 20, maximumCount = 20_000

    private let document: PDFDocument
    private var count = 0

    init(_ document: PDFDocument) {
        self.document = document
    }

    var entries: [PDFEntry] {
        guard let root = document.outlineRoot else { return [] }
        var contents = self
        return contents.children(of: root, depth: 0)
    }

    private mutating func children(of parent: PDFOutline, depth: Int) -> [PDFEntry] {
        guard depth < Self.maximumDepth else { return [] }
        var entries: [PDFEntry] = []
        for index in 0..<parent.numberOfChildren {
            guard count < Self.maximumCount, let line = parent.child(at: index) else { break }
            let id = count
            count += 1
            let title = (line.label ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let children = children(of: line, depth: depth + 1)
            entries.append(PDFEntry(id: id, title: title, page: page(of: line), children: children))
        }
        return entries
    }

    private func page(of line: PDFOutline) -> Int? {
        let destination = line.destination ?? (line.action as? PDFActionGoTo)?.destination
        guard let page = destination?.page else { return nil }
        let index = document.index(for: page)
        return (0..<document.pageCount).contains(index) ? index : nil
    }
}
#endif
