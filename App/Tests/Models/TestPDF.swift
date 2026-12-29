import Foundation
import PDFCore
import TextCore

/// Takes the place of PDFKit, which exists only on Apple systems. Its files are texts with a form feed between
/// the pages. A protected one starts with its password: "secret|first page".
struct TestPDF: PDFTools {
    func open(_ file: URL, password: String?) async throws -> any PDFFile {
        let text = try String(contentsOf: file, encoding: .utf8)
        if text.isEmpty { throw PDFError.damaged }
        let parts = text.split(separator: "|", maxSplits: 1)
        if parts.count == 2 {
            guard let password else { throw PDFError.passwordRequired }
            guard password == parts[0] else { throw PDFError.wrongPassword }
        }
        let pages = parts[parts.count - 1].split(separator: "\u{0C}", omittingEmptySubsequences: false)
        return Pages(texts: pages.map(String.init))
    }

    private struct Pages: PDFFile {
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
    }
}
