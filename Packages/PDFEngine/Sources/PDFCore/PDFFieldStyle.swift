import Foundation

extension PDFColor {
    /// The numbers of the PDF standard: one for grey, three for red, green and blue, four for the colours of
    /// print. Nil without numbers, which means transparent.
    public init?(components: [Double], opacity: Double = 1) {
        let parts = components.map { min(max($0, 0), 1) }
        switch parts.count {
        case 1: self.init(red: parts[0], green: parts[0], blue: parts[0], opacity: opacity)
        case 3: self.init(red: parts[0], green: parts[1], blue: parts[2], opacity: opacity)
        case 4:
            let light = 1 - parts[3]
            self.init(
                red: (1 - parts[0]) * light, green: (1 - parts[1]) * light, blue: (1 - parts[2]) * light,
                opacity: opacity
            )
        default: return nil
        }
    }
}

/// Font, size and colour as the PDF standard writes them for a text that can be changed: "/Helv 12 Tf 0 g".
public struct PDFTextStyle: Hashable, Sendable {
    /// The name in the file, without the slash.
    public let font: String
    /// Nil when the text has to fit into its area.
    public let size: Double?
    public let color: PDFColor

    public init(font: String = "", size: Double? = nil, color: PDFColor = .init(red: 0, green: 0, blue: 0)) {
        self.font = font
        self.size = size
        self.color = color
    }

    public init(operators: String) {
        var font = "", size: Double?, color = PDFColor(red: 0, green: 0, blue: 0)
        var numbers: [Double] = []
        for word in operators.split(whereSeparator: \.isWhitespace) {
            if let number = Double(word) {
                numbers.append(number)
                continue
            }
            switch word {
            case "Tf": size = numbers.last.flatMap { $0 > 0 ? $0 : nil }
            case "g", "rg", "k": color = PDFColor(components: numbers) ?? color
            default: if word.first == "/" { font = String(word.dropFirst()) }
            }
            numbers = []
        }
        self.init(font: font, size: size, color: color)
    }

    // Acrobat calls its fonts Helv, HeBo, TiRo, TiBo, Cour and CoBo. Others take the name of the standard font.
    public var isBold: Bool { font.contains("Bold") || ["HeBo", "TiBo", "CoBo"].contains(font) }
    public var hasSerifs: Bool { font.hasPrefix("Ti") }
    public var isMonospaced: Bool { font.hasPrefix("Cour") || font == "CoBo" }
}

/// How a form shows a field at one place.
public struct PDFFieldStyle: Hashable, Sendable {
    public enum Alignment: Int, Hashable, Sendable {
        case left, center, right
    }

    public enum Border: Hashable, Sendable {
        case solid, dashed, raised, sunken, underline
    }

    /// The sign in a box or a circle that is switched on.
    public enum Symbol: Hashable, Sendable {
        case check, cross, circle, diamond, square, star
    }

    public let text: PDFTextStyle
    public let alignment: Alignment
    public let background: PDFColor?
    public let borderColor: PDFColor?
    public let borderWidth: Double
    public let border: Border
    public let symbol: Symbol
    /// How far the content is turned, against the clock: 0, 90, 180 or 270 degrees.
    public let turn: Int
    /// With a number, every letter stands in a box of its own.
    public let boxes: Int?

    public init(
        text: PDFTextStyle = PDFTextStyle(), alignment: Alignment = .left, background: PDFColor? = nil,
        borderColor: PDFColor? = nil, borderWidth: Double = 1, border: Border = .solid, symbol: Symbol = .check,
        turn: Int = 0, boxes: Int? = nil
    ) {
        self.text = text
        self.alignment = alignment
        self.background = background
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.border = border
        self.symbol = symbol
        self.turn = turn
        self.boxes = boxes
    }
}
