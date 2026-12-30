import Foundation
import PDFKit
import Testing
import UIKit
import WebKit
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

    /// Only writes down what iOS does, so that one run explains a wrong result.
    @Test func notesHowIOSPrints() async throws {
        guard let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"] else { return }
        var facts: [String] = []
        for isInWindow in [false, true] {
            let page = WordPage(), file = try WordFile(Self.rich)
            page.view.frame = CGRect(x: 0, y: 0, width: 800, height: 1_000)
            let window = isInWindow ? UIWindow(frame: page.view.frame) : nil
            window?.addSubview(page.view)
            window?.isHidden = false
            _ = try await page.open(try file.page(), changed: nil)
            let parts = try await page.print()
            let height = try await page.printedHeight(width: 451)
            let formatter = page.view.viewPrintFormatter(), renderer = UIPrintPageRenderer()
            renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
            renderer.setValue(CGRect(x: 0, y: 0, width: 595, height: 842), forKey: "paperRect")
            renderer.setValue(CGRect(x: 72, y: 72, width: 451, height: 698), forKey: "printableRect")
            let pdf = try await page.view.pdf(configuration: WKPDFConfiguration())
            let box = PDFDocument(data: pdf)?.page(at: 0)?.bounds(for: .mediaBox) ?? .zero
            facts.append("""
                in a window: \(isInWindow), parts: \(parts), height: \(height), pages: \(renderer.numberOfPages), \
                picture: \(pdf.count) bytes, \(box.size)
                """)
            window?.isHidden = true
        }
        try facts.joined(separator: "\n").write(
            to: URL(filePath: folder).appending(path: "print-facts.txt"), atomically: true, encoding: .utf8
        )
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
        edits.margins[0] = [.paragraph(WordParagraph(inlines: [.text("Ýokarky setir", marks)]))]
        edits.margins[1] = [.paragraph(WordParagraph(inlines: [
            .text("Sahypa ", marks), .kept(WordKept(kind: .pageNumber, label: "1"), marks),
        ]))]
        edits.body = (1...150).map { .paragraph(WordParagraph(inlines: [.text("Setir \($0)", marks)])) }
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
