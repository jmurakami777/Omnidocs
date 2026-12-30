import UIKit

/// Pictures as the pages of a PDF file.
enum PicturePrinter {
    /// A4, in points.
    nonisolated private static let paper = CGSize(width: 595.3, height: 841.9)

    nonisolated static func writePDF(
        _ files: [URL], title: String, to target: URL, _ progress: ProgressHandler
    ) async throws {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "OmniDocs"]
        var failure: (any Error)?
        try UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: paper), format: format)
            .writePDF(to: target) { context in
                for (index, file) in files.enumerated() where failure == nil && !Task.isCancelled {
                    autoreleasepool {
                        do {
                            try draw(file, in: context)
                        } catch {
                            failure = error
                        }
                    }
                    progress(Double(index + 1) / Double(files.count))
                }
            }
        // The file is thrown away when something went wrong.
        if let failure { throw failure }
        try Task.checkCancellation()
    }

    /// The page is turned like the picture. Small pictures are not made larger.
    nonisolated private static func draw(_ file: URL, in context: UIGraphicsPDFRendererContext) throws {
        let picture = try PictureFile(file)
        guard let image = UIImage(data: picture.data) else { throw PictureError.unreadable }
        let isWide = picture.width > picture.height
        let page = isWide ? CGSize(width: paper.height, height: paper.width) : paper
        let scale = min(page.width / picture.width, page.height / picture.height, 1)
        let size = CGSize(width: picture.width * scale, height: picture.height * scale)
        context.beginPage(withBounds: CGRect(origin: .zero, size: page), pageInfo: [:])
        image.draw(in: CGRect(
            x: (page.width - size.width) / 2, y: (page.height - size.height) / 2, width: size.width, height: size.height
        ))
    }
}
