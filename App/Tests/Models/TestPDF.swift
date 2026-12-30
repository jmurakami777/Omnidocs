import Foundation
@testable import OmniDocs
import PDFCore
import TextCore

/// Takes the place of PDFKit, which exists only on Apple systems, and of everything that writes PDF files.
///
/// Its files are texts with a form feed between the pages. On a page, "{name=value}" is a field of a form,
/// "<signed>" a digital signature, "<title x>" the title of the document and "<broken>" something that prevents
/// changes. A protected file begins with its password and "|", or with two: "read>change|". With the first of two
/// the reader may only add marks.
struct TestPDF {
    /// How long it takes to write a file.
    var pause = Duration.zero

    struct Content {
        var opening: String?
        var changing: String?
        var pages: [String]

        init(opening: String?, changing: String?, pages: [String]) {
            self.opening = opening
            self.changing = changing
            self.pages = pages
        }

        init(_ file: URL) throws {
            let text = try String(contentsOf: file, encoding: .utf8)
            if text.isEmpty { throw PDFError.damaged }
            let parts = text.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let passwords = parts.count == 2
                ? parts[0].split(separator: ">", omittingEmptySubsequences: false).map(String.init) : []
            opening = passwords.first
            changing = passwords.count == 2 ? passwords[1] : nil
            pages = parts[parts.count - 1].split(separator: "\u{0C}", omittingEmptySubsequences: false)
                .map(String.init)
        }

        func protection(_ password: String?) throws -> PDFProtection? {
            guard let opening else { return nil }
            if let password, password == changing ?? opening {
                return PDFProtection(cipher: .aes256, permissions: .all, isOwner: true)
            }
            if opening == password ?? "" {
                return PDFProtection(cipher: .aes256, permissions: .commenting, isOwner: false)
            }
            throw password == nil ? PDFError.passwordRequired : .wrongPassword
        }

        func write(to file: URL) throws {
            let passwords = opening.map { $0 + (changing.map { ">\($0)" } ?? "") + "|" } ?? ""
            try Data((passwords + pages.joined(separator: "\u{0C}")).utf8).write(to: file)
        }

        /// What stands between these signs.
        func parts(_ start: Character, _ end: Character) -> [String] {
            pages.flatMap { page in
                page.split(separator: start, omittingEmptySubsequences: false).dropFirst()
                    .compactMap { $0.split(separator: end, omittingEmptySubsequences: false).first.map(String.init) }
            }
        }
    }

    private func open(_ file: URL, _ password: String?) throws -> Content {
        let content = try Content(file)
        _ = try content.protection(password)
        return content
    }
}

// MARK: Reading

extension TestPDF: PDFTools {
    var recognitionLanguages: [String] { ["en-US", "ko-KR", "ru-RU"] }

    func open(_ file: URL, password: String?) async throws -> any PDFFile {
        Reader(texts: try open(file, password).pages.map { $0.replacing(/<[^>]*>/, with: "") })
    }

    private struct Reader: PDFFile {
        let texts: [String]

        func info() async -> PDFInfo { PDFInfo(pageCount: texts.count) }

        func hits(of phrase: SearchableText.Phrase, on pages: Range<Int>, limit: Int) async -> [PDFHit] {
            var hits: [PDFHit] = []
            for page in pages where hits.count < limit {
                hits += PDFHit.hits(
                    of: phrase, in: SearchableText(texts[page]), original: texts[page], page: page,
                    limit: limit - hits.count
                )
            }
            return hits
        }

        func text(of page: Int) async -> String { texts[page] }

        func picture(of page: Int, as format: PDFPictureFormat, resolution: Double) async throws -> Data {
            Data("\(format) \(Int(resolution)) \(texts[page])".utf8)
        }

        /// The areas do not matter: whatever stands in brackets counts as covered.
        func covering(_ areas: [PDFArea], on page: Int) async throws -> PDFCoveredPage {
            let words = texts[page].split(separator: " ").map(String.init)
            return PDFCoveredPage(
                image: Data([1]),
                words: words.filter { !$0.hasPrefix("[") }.map { PDFWord(text: $0, corners: []) },
                covered: words.filter { $0.hasPrefix("[") }
            )
        }

        /// A page with a space on it is a scan with text, a page without anything has none.
        func recognizedWords(on page: Int, languages: [String]) async throws -> [PDFWord] {
            texts[page].isEmpty ? [] : (["scan"] + languages).map { PDFWord(text: $0, corners: []) }
        }
    }
}

// MARK: Writing

extension TestPDF: PDFChanging {
    func contents(of file: URL, password: String?) async throws -> PDFContents {
        let content = try open(file, password)
        if content.parts("<", ">").contains("broken") { throw PDFError.damaged }
        return PDFContents(
            pages: content.pages.map { _ in
                PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 600, height: 800))
            },
            form: PDFForm(content.parts("{", "}").map { field in
                let parts = field.split(separator: "=", omittingEmptySubsequences: false).map(String.init)
                return PDFField(
                    name: parts[0], kind: .text(isMultiline: false, limit: nil), places: [], value: .text(parts[1])
                )
            }),
            isSigned: content.parts("<", ">").contains("signed")
        )
    }

    func sideTexts(of file: URL, password: String?) async throws -> [PDFSideText] {
        try open(file, password).parts("<", ">").filter { $0.hasPrefix("title ") }.map {
            PDFSideText(key: "Title", text: String($0.dropFirst(6)))
        }
    }

    func write(_ version: PDFVersion, to target: URL, progress: @escaping PDFProgress) async throws -> Set<PDFLoss> {
        try await Task.sleep(for: pause)
        let base = try open(version.file, version.password)
        let files = try version.files.mapValues { try open($0.url, $0.password) }
        let pages = try version.changes.pages.map { page in
            let text = switch page.source {
            case .original(let number): base.pages[number]
            case .file(let id, let number): files[id]?.pages[number] ?? "missing"
            case .blank: "blank"
            }
            return try write(page, text, version)
        }
        try Content(opening: base.opening, changing: base.changing, pages: pages).write(to: target)
        progress(1)
        return base.parts("<", ">").contains("signed") ? [.signatures] : []
    }

    /// "page @90 *note" is a page that was turned and has a mark.
    private func write(_ page: PDFPlacedPage, _ text: String, _ version: PDFVersion) throws -> String {
        var text = text.replacing("<signed>", with: "")
        for (name, value) in version.changes.values {
            text = text.replacing(try Regex("\\{\(name)=[^}]*\\}"), with: "{\(name)=\(value.text)}")
        }
        if page.rotation != 0 { text += " @\(page.rotation)" }
        if page.crop != nil { text += " #" }
        for mark in version.changes.marks where mark.page == page.id {
            // An area that is only marked has no place in a file.
            if mark.isCover { throw PDFError.unsupported }
            text += " *\(mark.text ?? "mark")"
        }
        if version.images[page.id] != nil { text = "picture" }
        if let words = version.words[page.id] { text += " " + words.map(\.text).joined(separator: " ") }
        if version.flattening != .nothing {
            text = text.replacing(/\{\w+=([^}]*)\}/) { $0.output.1 }
        }
        return version.removesDetails ? text.replacing(/<title [^>]*>/, with: "") : text
    }
}

// MARK: Protecting

extension TestPDF: PDFProtecting {
    func protection(of file: URL, password: String?) async throws -> PDFProtection? {
        try Content(file).protection(password)
    }

    func protect(
        _ file: URL, password: String?, with passwords: PDFPasswords, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        var content = try openAsOwner(file, password)
        content.opening = passwords.opening ?? ""
        content.changing = passwords.changing
        try content.write(to: target)
    }

    func protect(
        _ file: URL, like original: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        var content = try Content(file)
        let model = try open(original, password)
        content.opening = model.opening
        content.changing = model.changing
        try content.write(to: target)
    }

    func unprotected(_ file: URL, password: String?) async throws -> Data {
        Data(try open(file, password).pages.joined(separator: "\u{0C}").utf8)
    }

    func unprotect(_ file: URL, password: String?, to target: URL, progress: @escaping PDFProgress) async throws {
        var content = try openAsOwner(file, password)
        content.opening = nil
        content.changing = nil
        try content.write(to: target)
    }

    private func openAsOwner(_ file: URL, _ password: String?) throws -> Content {
        let content = try Content(file)
        guard try content.protection(password)?.isOwner != false else { throw PDFError.ownerPasswordRequired }
        return content
    }
}
