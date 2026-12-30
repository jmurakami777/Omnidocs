import CoreGraphics
import Foundation
import PDFKit
import SheetCore
import SlideCore
import Testing
import UIKit
@testable import OmniDocs

/// Excel files, slides and pictures that become PDF files.
@MainActor
@Suite(.serialized)
struct OfficePrintTests {
    private static let samples = ProcessInfo.processInfo.environment["SAMPLE_DIR"].map { URL(filePath: $0) }
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
    private let tools = OfficeTools.device

    init() throws { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }

    private func document(_ name: String, _ write: (URL) async throws -> Void) async throws -> PDFDocument {
        let target = folder.appending(path: "\(name).pdf")
        try await write(target)
        let document = try #require(PDFDocument(url: target))
        if let samples = Self.samples {
            try? FileManager.default.copyItem(at: target, to: samples.appending(path: "\(name).pdf"))
            for index in 0..<min(document.pageCount, 4) {
                let size = CGSize(width: 1_000, height: 1_000)
                let picture = document.page(at: index)?.thumbnail(of: size, for: .mediaBox)
                try picture?.pngData()?.write(to: samples.appending(path: "screen-\(name)-\(index + 1).png"))
            }
        }
        return document
    }

    private func words(_ document: PDFDocument, _ page: Int) -> String {
        (document.page(at: page)?.string ?? "").precomposedStringWithCanonicalMapping
    }

    private func picture(_ size: CGSize, _ color: UIColor) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            color.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    @Test func printsASheet() async throws {
        let file = folder.appending(path: "Budget.xlsx")
        try DemoSheet.write(to: file)
        var book = try Workbook(file)
        book.fitUnknownRows(tools.sheetMeasure.height)
        let state = await WorkbookEngine(book).state
        let document = try await document("office-sheet") { target in
            try await tools.printSheets(state, "Budget", target) { _ in }
        }
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Budget")
        let all = (document.string ?? "").precomposedStringWithCanonicalMapping
        #expect(all.contains("4,330.50"), "\(all.prefix(500))")
        #expect(document.pageCount >= 2, "Each sheet begins on a new page")
    }

    /// The pages show the same as the slides on the screen.
    @Test func printsSlides() async throws {
        let file = folder.appending(path: "Plan.pptx")
        try DemoSlides.write(to: file, picture: picture(CGSize(width: 300, height: 200), .systemTeal))
        if let samples = Self.samples {
            try? FileManager.default.copyItem(at: file, to: samples.appending(path: "deck-demo.pptx"))
        }
        let deck = try Deck(file)
        let document = try await document("office-slides") { target in
            try await tools.slides.printPDF(deck, "Plan", target) { _ in }
        }
        #expect(document.pageCount == 3, "Hidden slides are left out")
        let size = try #require(document.page(at: 0)).bounds(for: .mediaBox).size
        #expect(abs(size.width - 960) < 1 && abs(size.height - 540) < 1, "\(size)")
        #expect(words(document, 0).contains("Meselename"), "\(words(document, 0))")
        #expect(words(document, 2).contains("서울"), "\(words(document, 2))")
    }

    @Test func printsPictures() async throws {
        let wide = folder.appending(path: "1.png"), high = folder.appending(path: "2.png")
        try picture(CGSize(width: 400, height: 200), .red).write(to: wide)
        try picture(CGSize(width: 200, height: 400), .blue).write(to: high)
        let document = try await document("office-pictures") { target in
            try await tools.printPictures([wide, high], "Photos", target) { _ in }
        }
        #expect(document.pageCount == 2)
        let sizes = (0..<2).compactMap { document.page(at: $0)?.bounds(for: .mediaBox).size }
        #expect(sizes[0].width > sizes[0].height && sizes[1].width < sizes[1].height, "\(sizes)")
    }

    @Test func refusesWhatIsNoPicture() async throws {
        let file = folder.appending(path: "1.png"), target = folder.appending(path: "x.pdf")
        try Data("no picture".utf8).write(to: file)
        await #expect(throws: (any Error).self) { try await tools.printPictures([file], "x", target) { _ in } }
    }
}
