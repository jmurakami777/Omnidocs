import UIKit
import WebKit
import WordCore

/// Prints a text with the page of the editor. Nobody sees this one.
@MainActor
final class WordPrinter: WordPrinting {
    func text(of file: WordFile) async throws -> String { try await page(of: file).plainText() }

    func printPDF(
        of file: WordFile, named title: String, to target: URL, _ progress: ProgressHandler
    ) async throws {
        let page = try await page(of: file)
        let plan = WordPrintPlan(
            pieces: try await page.print(), sections: file.sections, hasEvenPages: file.hasEvenPages
        )
        let margins = try await margins(of: file, plan)
        let heights = margins.mapValues { $0.height }
        var texts: [Data] = [], counts: [Int] = []
        for part in plan.parts {
            try Task.checkCancellation()
            try await page.showParts(part.first, part.last)
            let area = CGRect(plan.text(of: part, heights: heights))
            let renderer = WordSheetRenderer(section: part.section, text: area)
            renderer.addPrintFormatter(page.view.viewPrintFormatter(), startingAtPageAt: 0)
            texts.append(renderer.pdf())
            counts.append(renderer.numberOfPages)
            progress(0.5 * Double(texts.count) / Double(plan.parts.count))
        }
        let sheets = plan.sheets(counts)
        var pictures: [[WordPrintedMargin]] = []
        for sheet in sheets {
            try Task.checkCancellation()
            let part = plan.parts[sheet.part]
            var all: [WordPrintedMargin] = []
            for number in sheet.margins {
                guard let margin = margins[number], margin.height > 0 else { continue }
                all.append(WordPrintedMargin(
                    pdf: try await margin.pdf(width: part.section.textWidth, sheet.number, of: sheets.count),
                    area: CGRect(plan.area(of: number, height: margin.height, in: part))
                ))
            }
            pictures.append(all)
            progress(0.5 + 0.4 * Double(pictures.count) / Double(sheets.count))
        }
        try await WordSheets.write(texts, sheets, pictures, title: title, to: target)
        progress(1)
    }

    private func page(of file: WordFile, margin: Int? = nil) async throws -> WordPage {
        let page = WordPage()
        page.view.frame = CGRect(x: 0, y: 0, width: 800, height: 1_000)
        page.pictures = { name in file.media(name).map { WordPictureData(data: $0.data, type: $0.type) } }
        _ = try await page.open(try file.page(margin: margin), changed: nil)
        return page
    }

    /// The headers and footers that appear somewhere and are not empty.
    private func margins(of file: WordFile, _ plan: WordPrintPlan) async throws -> [Int: Margin] {
        var margins: [Int: Margin] = [:]
        for part in plan.parts {
            for number in plan.margins(of: part).values where margins[number] == nil {
                guard file.isWritten(number) else { continue }
                let page = try await page(of: file, margin: number)
                _ = try await page.print()
                margins[number] = Margin(page, height: try await page.printedHeight(width: part.section.textWidth))
            }
        }
        return margins
    }

    /// One header or footer. The same picture serves all sheets, unless it shows the number of the page.
    @MainActor
    private final class Margin {
        let height: Double
        private let page: WordPage
        private var known: (width: Double, pdf: Data)?

        init(_ page: WordPage, height: Double) {
            self.page = page
            self.height = height
        }

        func pdf(width: Double, _ number: Int, of count: Int) async throws -> Data {
            if let known, known.width == width { return known.pdf }
            // The page counts 96 pixels for each inch, and paper 72 points.
            let size = CGSize(width: width * 4 / 3, height: height * 4 / 3)
            page.view.frame = CGRect(origin: .zero, size: size)
            _ = try await page.printedHeight(width: width)
            let hasNumbers = try await page.printNumbers(number, of: count)
            let configuration = WKPDFConfiguration()
            configuration.rect = CGRect(origin: .zero, size: size)
            let pdf = try await page.view.pdf(configuration: configuration)
            if !hasNumbers { known = (width, pdf) }
            return pdf
        }
    }
}

/// Divides the text of one part into sheets.
private final class WordSheetRenderer: UIPrintPageRenderer {
    private let paper: CGRect
    private let text: CGRect

    init(section: WordSection, text: CGRect) {
        paper = CGRect(x: 0, y: 0, width: section.width, height: section.height)
        self.text = text
        super.init()
    }

    override var paperRect: CGRect { paper }
    override var printableRect: CGRect { text }

    func pdf() -> Data {
        UIGraphicsPDFRenderer(bounds: paper).pdfData { context in
            prepare(forDrawingPages: NSRange(location: 0, length: numberOfPages))
            for page in 0..<numberOfPages {
                context.beginPage()
                drawPage(at: page, in: paper)
            }
        }
    }
}

private struct WordPrintedMargin: Sendable {
    let pdf: Data
    let area: CGRect
}

/// Puts the texts together with their headers and footers.
private enum WordSheets {
    /// - Parameters:
    ///   - texts: one PDF file for each part.
    ///   - margins: for each sheet.
    static func write(
        _ texts: [Data], _ sheets: [WordPrintPlan.Sheet], _ margins: [[WordPrintedMargin]], title: String,
        to target: URL
    ) async throws {
        let texts = texts.map(document)
        let information = [kCGPDFContextTitle: title, kCGPDFContextCreator: "OmniDocs"] as CFDictionary
        guard let context = CGContext(target as CFURL, mediaBox: nil, information) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for (sheet, margins) in zip(sheets, margins) {
            try Task.checkCancellation()
            // Pages of a PDF file count from 1.
            guard let text = texts[sheet.part]?.page(at: sheet.index + 1) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            var paper = text.getBoxRect(.mediaBox)
            context.beginPage(mediaBox: &paper)
            for margin in margins {
                guard let page = document(margin.pdf)?.page(at: 1) else { continue }
                let box = page.getBoxRect(.mediaBox)
                context.saveGState()
                // PDF pages count from below.
                context.translateBy(x: margin.area.minX, y: paper.height - margin.area.maxY)
                context.scaleBy(x: margin.area.width / box.width, y: margin.area.height / box.height)
                context.translateBy(x: -box.minX, y: -box.minY)
                context.drawPDFPage(page)
                context.restoreGState()
            }
            context.drawPDFPage(text)
            context.endPage()
        }
        context.closePDF()
    }

    private static func document(_ data: Data) -> CGPDFDocument? {
        CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)
    }
}

extension CGRect {
    fileprivate init(_ area: WordPrintPlan.Area) {
        self.init(x: area.x, y: area.y, width: area.width, height: area.height)
    }
}
