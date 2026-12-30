import FormulaCore
import OOXMLCore

/// How a cell looks.
public struct CellLook: Hashable, Sendable {
    public enum Underline: String, Sendable {
        case single, double
        case singleAccounting, doubleAccounting
    }

    public enum Horizontal: String, Sendable {
        /// Numbers to the right, texts to the left.
        case general
        case left, center, right, fill, justify, centerContinuous, distributed
    }

    public enum Vertical: String, Sendable { case top, center, bottom, justify, distributed }

    public enum Edge: String, CaseIterable, Sendable { case left, right, top, bottom }

    public struct Line: Hashable, Sendable {
        public enum Style: String, CaseIterable, Sendable {
            case thin, medium, thick, double, hair, dotted, dashed, dashDot, dashDotDot, mediumDashed
            case mediumDashDot, mediumDashDotDot, slantDashDot

            public var width: Double {
                switch self {
                case .hair: 0.5
                case .thin, .dotted, .dashed, .dashDot, .dashDotDot: 1
                case .thick, .double: 3
                default: 2
                }
            }
        }

        public var style: Style
        /// Nil: black.
        public var color: SheetColor?

        public init(_ style: Style, color: SheetColor? = nil) {
            self.style = style
            self.color = color
        }
    }

    public var fontName = "Calibri"
    public var fontSize = 11.0
    public var isBold = false
    public var isItalic = false
    public var isStruck = false
    public var underline: Underline?
    public var textColor: SheetColor?
    public var fill: SheetColor?
    public var lines: [Edge: Line] = [:]
    public var format = NumberFormat.general
    public var horizontal = Horizontal.general
    public var vertical = Vertical.bottom
    public var wraps = false
    public var shrinks = false
    public var indent = 0
    /// In degrees, from -90 to 90. 255: letters below each other.
    public var rotation = 0
    /// Cannot be changed while the sheet is protected.
    public var isLocked = true

    public init() {}
}

/// One thing that somebody changes about the look of cells.
public enum LookChange: Hashable, Sendable {
    case bold(Bool), italic(Bool), struck(Bool)
    case underline(CellLook.Underline?)
    case fontName(String)
    case fontSize(Double)
    case textColor(SheetColor?)
    case fill(SheetColor?)
    /// Nil inside: no line. What is not named stays.
    case lines([CellLook.Edge: CellLook.Line?])
    case format(String)
    case horizontal(CellLook.Horizontal)
    case vertical(CellLook.Vertical)
    case wraps(Bool)
    case indent(Int)
    /// As a new cell.
    case plain
}

// MARK: Reading

extension CellLook {
    mutating func readFont(_ xml: XMLElement) {
        fontName = xml.first("name")?["val"] ?? fontName
        fontSize = xml.first("sz")?["val"].flatMap { Double($0) } ?? fontSize
        isBold = xml.flag("b", attribute: "val") ?? false
        isItalic = xml.flag("i", attribute: "val") ?? false
        isStruck = xml.flag("strike", attribute: "val") ?? false
        if let line = xml.first("u"), line["val"] != "none" {
            underline = line["val"].flatMap(Underline.init(rawValue:)) ?? .single
        }
        textColor = SheetColor(xml.first("color"))
    }

    mutating func readFill(_ xml: XMLElement) {
        if let pattern = xml.first("patternFill") {
            switch pattern["patternType"] {
            case nil, "none": fill = nil
            case "solid": fill = SheetColor(pattern.first("fgColor")) ?? SheetColor(pattern.first("bgColor"))
            // Dots and stripes are shown as an even color.
            default: fill = SheetColor(pattern.first("bgColor")) ?? .rgb(0xD9D9D9)
            }
        } else if let gradient = xml.first("gradientFill") {
            fill = SheetColor(gradient.first("stop")?.first("color"))
        }
    }

    mutating func readBorder(_ xml: XMLElement) {
        for edge in Edge.allCases {
            // Strict files call them by the direction of writing.
            let other: [Edge: String] = [.left: "start", .right: "end"]
            guard let line = xml.first(edge.rawValue) ?? other[edge].flatMap({ xml.first($0) }),
                let style = line["style"].flatMap(Line.Style.init(rawValue:)) else { continue }
            lines[edge] = Line(style, color: SheetColor(line.first("color")))
        }
    }

    mutating func readAlignment(_ xml: XMLElement) {
        horizontal = xml["horizontal"].flatMap(Horizontal.init(rawValue:)) ?? .general
        vertical = xml["vertical"].flatMap(Vertical.init(rawValue:)) ?? .bottom
        wraps = xml["wrapText"] == "1" || xml["wrapText"] == "true"
        shrinks = xml["shrinkToFit"] == "1" || xml["shrinkToFit"] == "true"
        indent = min(max(xml["indent"].flatMap { Int($0) } ?? 0, 0), 250)
        // From 91 to 180 it turns downwards.
        let turned = xml["textRotation"].flatMap { Int($0) } ?? 0
        rotation = (91...180).contains(turned) ? 90 - turned : turned
    }
}
