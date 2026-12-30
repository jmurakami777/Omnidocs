#if canImport(UIKit)
import Dispatch
import PDFCore
import PDFKit
import TextCore
import UIKit
import Vision

/// PDF files as iOS reads them.
public struct PDFKitTools: PDFTools {
    private let protector: any PDFProtecting

    public init(protector: any PDFProtecting) {
        self.protector = protector
    }

    public var recognitionLanguages: [String] {
        (try? VNRecognizeTextRequest().supportedRecognitionLanguages()) ?? []
    }

    public func open(_ file: URL, password: String?) async throws -> any PDFFile {
        do {
            return try await PDFWorker(.file(file, password: password))
        } catch PDFError.wrongPassword {
            // PDFKit takes letters such as "ü" apart. Files of other apps do not open with such a password.
            let protection = try await protector.protection(of: file, password: password)
            let copy = try await protector.unprotected(file, password: password)
            let permissions = protection.map { $0.isOwner ? .all : $0.permissions } ?? .all
            return try await PDFWorker(.copy(copy, permissions))
        }
    }
}

/// A PDF file that can also be drawn.
public protocol PDFDrawing: PDFFile {
    /// The same file once more, for the screen. PDFKit does not allow two threads in one document.
    func document() async throws -> sending PDFDocument
    /// Not larger than `size`. Nil for a page that does not exist.
    func thumbnail(of page: Int, size: CGSize) async -> UIImage?
}

/// Where a document comes from.
enum PDFSource: Sendable {
    case file(URL, password: String?)
    /// Without the protection of its file, and what this protection allowed.
    case copy(Data, PDFPermissions)

    func open() throws -> sending PDFDocument {
        switch self {
        case .file(let url, let password): return try PDFDocument.open(url, password: password)
        case .copy(let data, _):
            guard let document = PDFDocument(data: data) else { throw PDFError.damaged }
            return document
        }
    }
}

/// Reads one file on a thread of its own.
actor PDFWorker: PDFDrawing {
    /// In UTF-16. Long books are read again instead of filling the memory.
    private static let maximumRemembered = 3_000_000

    private let queue = DispatchSerialQueue(label: "com.omnidocs.pdf", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let source: PDFSource
    private var pages = PDFDocument()
    private var texts: [Int: PageText] = [:]
    private var remembered = 0

    private struct PageText {
        let original: String
        let searchable: SearchableText
    }

    init(_ source: PDFSource) async throws {
        self.source = source
        try open()
    }

    private func open() throws { pages = try source.open() }

    /// Not on the thread of the worker, so that nothing of it is connected with the worker.
    nonisolated func document() async throws -> sending PDFDocument { try source.open() }

    func info() -> PDFInfo {
        let permissions = if case .copy(_, let permissions) = source { permissions } else { pages.permissions }
        return PDFInfo(
            pageCount: pages.pageCount, labels: (0..<pages.pageCount).map { pages.page(at: $0)?.label ?? "" },
            contents: PDFTable(pages).entries, permissions: permissions
        )
    }

    func hits(of phrase: SearchableText.Phrase, on pages: Range<Int>, limit: Int) -> [PDFHit] {
        var hits: [PDFHit] = []
        for page in pages {
            if Task.isCancelled || hits.count >= limit { break }
            autoreleasepool {
                let text = pageText(page)
                hits += PDFHit.hits(
                    of: phrase, in: text.searchable, original: text.original, page: page, limit: limit - hits.count
                )
            }
        }
        return hits
    }

    func text(of page: Int) -> String { autoreleasepool { pageText(page).original } }

    private func pageText(_ page: Int) -> PageText {
        if let text = texts[page] { return text }
        let original = pages.page(at: page)?.string ?? ""
        let text = PageText(original: original, searchable: SearchableText(original))
        remembered += original.utf16.count
        if remembered <= Self.maximumRemembered { texts[page] = text }
        return text
    }

    func thumbnail(of page: Int, size: CGSize) -> UIImage? {
        pages.page(at: page)?.thumbnail(of: size, for: .cropBox)
    }

    // MARK: Pages as pictures

    func covering(_ areas: [PDFArea], on page: Int) throws -> PDFCoveredPage {
        guard let page = pages.page(at: page) else { throw PDFError.damaged }
        return try autoreleasepool { try page.covering(areas) }
    }

    func picture(of page: Int, as format: PDFPictureFormat, resolution: Double) throws -> Data {
        guard let page = pages.page(at: page) else { throw PDFError.damaged }
        return try autoreleasepool { try page.picture(as: format, resolution: resolution) }
    }

    func recognizedWords(on page: Int, languages: [String]) throws -> [PDFWord] {
        guard let page = pages.page(at: page) else { throw PDFError.damaged }
        return try autoreleasepool { try page.recognizedWords(languages: languages) }
    }
}

extension PDFDocument {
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
private struct PDFTable {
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
