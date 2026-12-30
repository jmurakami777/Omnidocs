#if canImport(UIKit)
import PDFCore
import PDFKit
import UIKit

/// Draws the pictures that a PDF needs for its marks and fields, with fonts that every reader can show.
public struct PDFLookPainter: PDFLookDrawing {
    public init() {}

    public func pages(with looks: [PDFLook]) throws -> Data {
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw PDFError.tooMuchMemory }
        for look in looks {
            autoreleasepool {
                let area = look.area
                var page = CGRect(x: 0, y: 0, width: max(area.width, 1), height: max(area.height, 1))
                let size = Data(bytes: &page, count: MemoryLayout<CGRect>.size)
                context.beginPDFPage([kCGPDFContextMediaBox as String: size] as CFDictionary)
                context.translateBy(x: -area.x, y: -area.y)
                PDFBrush(context: context).draw(look)
                context.endPDFPage()
            }
        }
        context.closePDF()
        return data as Data
    }
}

/// A mark on the screen that is not in the file yet.
public final class PDFMarkAnnotation: PDFAnnotation {
    public let mark: PDFMark

    public init(_ mark: PDFMark) {
        self.mark = mark
        super.init(bounds: mark.frame.rect, forType: .stamp, withProperties: nil)
    }

    /// Only for archives, which the app does not use.
    public required init?(coder: NSCoder) { return nil }

    public override func draw(with box: PDFDisplayBox, in context: CGContext) {
        PDFBrush(context: context).draw(.mark(mark))
    }
}

/// A place of a form on the screen, with an answer that is not in the file yet.
public final class PDFAnswerAnnotation: PDFAnnotation {
    private let look: PDFFieldLook

    public init(_ look: PDFFieldLook, at area: PDFArea) {
        self.look = look
        super.init(bounds: area.rect, forType: .stamp, withProperties: nil)
    }

    /// Only for archives, which the app does not use.
    public required init?(coder: NSCoder) { return nil }

    public override func draw(with box: PDFDisplayBox, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: bounds.minX, y: bounds.minY)
        PDFBrush(context: context).draw(.field(look))
        context.restoreGState()
    }
}
#endif
