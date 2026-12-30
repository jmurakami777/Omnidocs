import SheetCore
import UIKit

/// The letters of cells, with the fonts of this device.
enum SheetText {
    static let measure = SheetMeasure { text, look, width in
        SheetText.height(of: text, look, width: width)
    } width: { text, look in
        SheetText.width(of: text, look)
    }

    /// - Parameter zoom: how much larger than in the file.
    static func font(_ look: CellLook, zoom: Double = 1) -> UIFont {
        OfficeFont.font(
            look.fontName, size: max(look.fontSize, 1) * zoom, isBold: look.isBold, isItalic: look.isItalic
        )
    }

    static func attributes(
        _ look: CellLook, zoom: Double = 1, color: UInt32? = nil, side: NSTextAlignment = .left
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = side
        paragraph.lineBreakMode = look.wraps ? .byWordWrapping : .byClipping
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(look, zoom: zoom), .foregroundColor: UIColor(rgb: color ?? 0), .paragraphStyle: paragraph,
        ]
        if look.isStruck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let underline = look.underline {
            let isDouble = underline == .double || underline == .doubleAccounting
            attributes[.underlineStyle] = (isDouble ? NSUnderlineStyle.double : .single).rawValue
        }
        return attributes
    }

    /// Without a format for it, a line break in a cell is not shown.
    static func shown(_ text: String, _ look: CellLook) -> String {
        if look.rotation == 255 { return text.map(String.init).joined(separator: "\n") }
        return look.wraps ? text : text.replacing("\n", with: "")
    }

    private static func width(of text: String, _ look: CellLook) -> Double {
        let size = (shown(text, look) as NSString).size(withAttributes: [.font: font(look)])
        return Double(size.width)
    }

    private static func height(of text: String, _ look: CellLook, width: Double?) -> Double {
        let font = font(look)
        guard let width else { return Double(font.lineHeight) + 2 }
        let room = CGSize(width: max(width, 1), height: .greatestFiniteMagnitude)
        let box = (text as NSString).boundingRect(
            with: room, options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes(look), context: nil
        )
        return Double(box.height) + 2
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat(rgb >> 16 & 0xFF) / 255, green: CGFloat(rgb >> 8 & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1
        )
    }
}
