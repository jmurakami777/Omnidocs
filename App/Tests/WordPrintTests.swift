import Foundation
import PDFKit
import Testing
import UIKit
import WordCore
@testable import OmniDocs

/// Word files that become PDF files.
@MainActor
@Suite(.serialized)
struct WordPrintTests {
    private static let rich = URL(filePath: #filePath)
        .appending(path: "../../../Packages/OfficeEngine/Tests/WordCoreTests/Files/rich.docx").standardizedFileURL

    private func printed(_ file: WordFile, as name: String) async throws -> PDFDocument {
        let target = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).pdf")
        try await WordPrinter().printPDF(of: file, named: "Şertnama", to: target) { _ in }
        let document = try #require(PDFDocument(url: target))
        if let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"].map({ URL(filePath: $0) }) {
            try? FileManager.default.copyItem(at: target, to: folder.appending(path: "word-\(name).pdf"))
            for index in 0..<min(document.pageCount, 4) {
                let size = CGSize(width: 1_000, height: 1_000)
                let picture = document.page(at: index)?.thumbnail(of: size, for: .mediaBox)
                try picture?.pngData()?.write(to: folder.appending(path: "screen-word-\(name)-\(index + 1).png"))
            }
        }
        return document
    }

    private func words(of document: PDFDocument, page: Int) -> String {
        (document.page(at: page)?.string ?? "").precomposedStringWithCanonicalMapping
    }

    @Test func printsAFileOfWord() async throws {
        let document = try await printed(try WordFile(Self.rich), as: "printed")
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Şertnama")
        let first = words(of: document, page: 0), all = (document.string ?? "").precomposedStringWithCanonicalMapping
        #expect(first.contains("Header: Şertnama"))
        for text in ["1-nji bölüm", "Глава 2. Пример текста", "제3장. 예시"] {
            #expect(all.contains(text), "\(text)")
        }
        #expect(!all.contains("End of section") && !all.contains("Page break"))
    }

    /// Each sheet has the header, and a footer with its own number.
    @Test func countsThePages() async throws {
        let empty = try WordFile(), url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).docx")
        let marks = WordTextStyle()
        var edits = WordEdits()
        edits.margins[0] = [.paragraph(WordParagraph("Ýokarky setir"))]
        edits.margins[1] = [.paragraph(WordParagraph(inlines: [
            .text("Sahypa ", marks), .kept(WordKept(kind: .pageNumber, label: "1"), marks),
        ]))]
        edits.body = (1...150).map { .paragraph(WordParagraph("Setir \($0)")) }
        try empty.write(edits, to: url)
        let document = try await printed(try WordFile(url), as: "numbers")
        #expect((3...6).contains(document.pageCount), "\(document.pageCount) pages")
        for page in 0..<document.pageCount {
            let words = words(of: document, page: page)
            #expect(words.contains("Ýokarky setir"), "\(page)")
            #expect(words.contains("Sahypa \(page + 1)"), "\(page): \(words.suffix(40))")
        }
        let all = document.string ?? ""
        #expect((1...150).allSatisfy { all.contains("Setir \($0)") })
        let size = try #require(document.page(at: 0)).bounds(for: .mediaBox).size
        #expect(abs(size.width - empty.sections[0].width) < 1 && abs(size.height - empty.sections[0].height) < 1)
    }

    @Test func writesPlainText() async throws {
        let text = try await WordPrinter().text(of: try WordFile(Self.rich))
        #expect(text.contains("1-nji bölüm") && text.contains("제3장. 예시"))
    }
}
