#if DEBUG
import PDFKit

/// An invented document for the UI tests: twelve pages, three chapters, three languages.
enum DemoPDF {
    private static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    private static let chapters = [
        (page: 0, title: "1-nji bölüm. Şertnama"), (page: 4, title: "Глава 2. Şertnama на русском языке"),
        (page: 8, title: "제3장. Şertnama 예시"),
    ]
    private static let lines = [
        "Türkmençe mysal: ä, ç, ž, ň, ö, ş, ü, ý.", "Пример текста: ёж, подъезд, щётка.", "예시 문서입니다.",
        "This is an invented document. It only shows how a page looks.",
    ]

    static func handbook() -> Data {
        let data = UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            for number in 0..<12 {
                context.beginPage()
                draw(number)
            }
        }
        guard let document = PDFDocument(data: data) else { return data }
        document.outlineRoot = contents(of: document)
        return document.dataRepresentation() ?? data
    }

    /// A page that is only a picture, like one from a scanner.
    static func scan() -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let picture = UIGraphicsImageRenderer(size: page.size, format: format).jpegData(
            withCompressionQuality: 0.8
        ) { context in
            UIColor.white.setFill()
            context.fill(page)
            for (index, line) in ["Protocol of the meeting", "Invented example", "Seoul 2027"].enumerated() {
                line.draw(
                    at: CGPoint(x: 60, y: 80 + index * 60), withAttributes: [.font: UIFont.systemFont(ofSize: 26)]
                )
            }
        }
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            UIImage(data: picture)?.draw(in: page)
        }
    }

    private static func draw(_ number: Int) {
        if let chapter = chapters.first(where: { $0.page == number }) {
            chapter.title.draw(
                in: CGRect(x: 60, y: 60, width: 475, height: 90),
                withAttributes: [.font: UIFont.boldSystemFont(ofSize: 28)]
            )
        }
        for line in 0..<20 {
            lines[(number + line) % lines.count].draw(
                at: CGPoint(x: 60, y: 170 + line * 28), withAttributes: [.font: UIFont.systemFont(ofSize: 14)]
            )
        }
        "\(number + 1)".draw(at: CGPoint(x: 290, y: 790), withAttributes: [.font: UIFont.systemFont(ofSize: 12)])
    }

    private static func contents(of document: PDFDocument) -> PDFOutline {
        let root = PDFOutline()
        for (index, chapter) in chapters.enumerated() {
            let line = PDFOutline()
            line.label = chapter.title
            if let page = document.page(at: chapter.page) {
                line.destination = PDFDestination(page: page, at: CGPoint(x: 0, y: 842))
            }
            root.insertChild(line, at: index)
        }
        return root
    }
}
#endif
