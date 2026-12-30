#if canImport(UIKit)
import CoreText
import PDFCore
import UIKit

/// A text with its font, ready to be measured and drawn. Letters that the font does not have, such as Korean ones,
/// come from another font of the system.
struct PDFLetters {
    private static let endless = 100_000.0

    private let text: NSAttributedString

    init(_ text: String, font: CTFont, color: PDFColor, alignment: PDFFieldStyle.Alignment = .left) {
        self.text = NSAttributedString(string: text, attributes: [
            Self.key(kCTFontAttributeName): font, Self.key(kCTForegroundColorAttributeName): color.cgColor,
            Self.key(kCTParagraphStyleAttributeName): Self.style(alignment),
        ])
    }

    private static func key(_ name: CFString) -> NSAttributedString.Key { NSAttributedString.Key(name as String) }

    private static func style(_ alignment: PDFFieldStyle.Alignment) -> CTParagraphStyle {
        let alignment: CTTextAlignment = switch alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        }
        return withUnsafePointer(to: alignment) { pointer in
            CTParagraphStyleCreate([CTParagraphStyleSetting(
                spec: .alignment, valueSize: MemoryLayout<CTTextAlignment>.size, value: pointer
            )], 1)
        }
    }

    // MARK: Several lines

    /// How much room the text needs when its lines are not longer than `width`.
    func size(width: Double) -> CGSize {
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            CTFramesetterCreateWithAttributedString(text), CFRange(), nil,
            CGSize(width: min(width, Self.endless), height: Self.endless), nil
        )
        // Rounded down, the last word would need a line of its own.
        return CGSize(width: size.width.rounded(.up) + 1, height: size.height.rounded(.up))
    }

    /// From the upper left corner on. The last line may be cut off, but it does not disappear.
    func draw(in box: PDFArea, _ context: CGContext) {
        let room = CGRect(x: box.x, y: box.y - Self.endless, width: box.width, height: box.height + Self.endless)
        let frame = CTFramesetterCreateFrame(
            CTFramesetterCreateWithAttributedString(text), CFRange(), CGPath(rect: room, transform: nil), nil
        )
        context.saveGState()
        context.clip(to: box.rect)
        context.textMatrix = .identity
        CTFrameDraw(frame, context)
        context.restoreGState()
    }

    // MARK: One line

    var width: Double { CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil) }

    /// - Parameters:
    ///   - x: where the first letter begins.
    ///   - y: the line on which the letters stand.
    func drawLine(x: Double, y: Double, _ context: CGContext) {
        context.textMatrix = .identity
        context.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
}

extension CTFont {
    static func helvetica(size: Double, isBold: Bool = false) -> CTFont {
        CTFontCreateWithName((isBold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    }

    /// The font of the device that comes closest to the one of the form.
    static func font(for style: PDFTextStyle, size: Double) -> CTFont {
        let name = if style.isMonospaced {
            style.isBold ? "CourierNewPS-BoldMT" : "CourierNewPSMT"
        } else if style.hasSerifs {
            style.isBold ? "TimesNewRomanPS-BoldMT" : "TimesNewRomanPSMT"
        } else {
            style.isBold ? "Helvetica-Bold" : "Helvetica"
        }
        return CTFontCreateWithName(name as CFString, size, nil)
    }

    var ascent: Double { Double(CTFontGetAscent(self)) }
    var descent: Double { Double(CTFontGetDescent(self)) }
    /// How far below the middle the letters stand, when the whole line is in the middle.
    var drop: Double { (ascent - descent) / 2 }
}

extension PDFColor {
    var cgColor: CGColor {
        let parts = [red, green, blue, opacity].map { CGFloat($0) }
        return CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: parts)
            ?? CGColor(red: parts[0], green: parts[1], blue: parts[2], alpha: parts[3])
    }
}

extension PDFArea {
    public init(_ rect: CGRect) {
        self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    public var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}

extension PDFPoint {
    public init(_ point: CGPoint) {
        self.init(x: point.x, y: point.y)
    }

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

/// How much room a text of a mark needs on the page.
public enum PDFTextMeasure {
    public static func size(of text: String, size: Double, width: Double) -> PDFSize {
        let size = PDFLetters(text, font: .helvetica(size: size), color: .black).size(width: width)
        return PDFSize(width: size.width, height: size.height)
    }
}
#endif
