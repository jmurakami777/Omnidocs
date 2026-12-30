import Foundation
import OOXMLCore

/// A color as the file names it.
public enum SheetColor: Hashable, Sendable {
    /// Red, green and blue, 8 bits each.
    case rgb(UInt32)
    /// One of the colors of the whole file, made lighter (up to 1) or darker (down to -1).
    case theme(Int, tint: Double)
    /// One of the old list.
    case indexed(Int)

    init?(_ xml: XMLElement?) {
        guard let xml, xml["auto"] == nil || xml["rgb"] != nil else { return nil }
        if let text = xml["rgb"], let number = UInt32(text.suffix(6), radix: 16) {
            self = .rgb(number)
        } else if let number = xml.whole("theme") {
            let tint = xml.decimal("tint") ?? 0
            self = .theme(number, tint: min(max(tint, -1), 1))
        } else if let number = xml.whole("indexed") {
            self = .indexed(number)
        } else {
            return nil
        }
    }

    func xml(_ name: String) -> XMLElement {
        switch self {
        case .rgb(let number): XMLElement(name, ["rgb": String(format: "FF%06X", number)])
        case .theme(let number, let tint): XMLElement(name, ["theme": "\(number)", "tint": tint == 0 ? nil : "\(tint)"])
        case .indexed(let number): XMLElement(name, ["indexed": "\(number)"])
        }
    }
}

/// The colors that the names in a file stand for.
public struct SheetPalette: Equatable, Sendable {
    private var theme: [UInt32]
    private var indexed: [UInt32]

    /// Those of Excel, from "light 1" to "followed link".
    private static let usualTheme: [UInt32] = [
        0xFFFFFF, 0x000000, 0xE7E6E6, 0x44546A, 0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x0563C1,
        0x954F72,
    ]
    /// No file changes them.
    static let firstColors: [UInt32] = [
        0x000000, 0xFFFFFF, 0xFF0000, 0x00FF00, 0x0000FF, 0xFFFF00, 0xFF00FF, 0x00FFFF,
    ]
    private static let usualIndexed: [UInt32] = {
        return firstColors + firstColors + [
            0x800000, 0x008000, 0x000080, 0x808000, 0x800080, 0x008080, 0xC0C0C0, 0x808080, 0x9999FF, 0x993366,
            0xFFFFCC, 0xCCFFFF, 0x660066, 0xFF8080, 0x0066CC, 0xCCCCFF, 0x000080, 0xFF00FF, 0xFFFF00, 0x00FFFF,
            0x800080, 0x800000, 0x008080, 0x0000FF, 0x00CCFF, 0xCCFFFF, 0xCCFFCC, 0xFFFF99, 0x99CCFF, 0xFF99CC,
            0xCC99FF, 0xFFCC99, 0x3366FF, 0x33CCCC, 0x99CC00, 0xFFCC00, 0xFF9900, 0xFF6600, 0x666699, 0x969696,
            0x003366, 0x339966, 0x003300, 0x333300, 0x993300, 0x993366, 0x333399, 0x333333,
        ]
    }()

    /// - Parameters:
    ///   - theme: the part of the file with its theme.
    ///   - styles: can have another list of old colors.
    init(theme: XMLElement? = nil, styles: XMLElement? = nil) {
        let scheme = theme?.at("a:themeElements", "a:clrScheme")
        let names = ["lt1", "dk1", "lt2", "dk2"] + (1...6).map { "accent\($0)" } + ["hlink", "folHlink"]
        self.theme = zip(names, Self.usualTheme).map { name, usual in
            guard let color = scheme?.first("a:" + name)?.elements.first else { return usual }
            return (color["lastClr"] ?? color["val"]).flatMap { UInt32($0, radix: 16) } ?? usual
        }
        let own = styles?.at("colors", "indexedColors")?.all("rgbColor") ?? []
        let known = own.map { $0["rgb"].flatMap { UInt32($0.suffix(6), radix: 16) } ?? 0 }
        indexed = known + Self.usualIndexed.dropFirst(known.count)
    }

    /// Red, green and blue. Nil: the color of the system, black for text and white for paper.
    public func rgb(_ color: SheetColor) -> UInt32? {
        switch color {
        case .rgb(let number): number
        case .indexed(let number): indexed.indices.contains(number) ? indexed[number] : nil
        case .theme(let number, let tint):
            theme.indices.contains(number) ? Self.tinted(theme[number], tint) : nil
        }
    }

    /// The colors of the theme, for a choice of colors.
    public var themeColors: [UInt32] { theme }

    /// Changes only how light a color is.
    static func tinted(_ color: UInt32, _ tint: Double) -> UInt32 {
        guard tint != 0 else { return color }
        let parts = [color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF].map { Double($0) / 255 }
        let most = max(parts[0], parts[1], parts[2]), least = min(parts[0], parts[1], parts[2])
        let light = (most + least) / 2, spread = most - least
        let new = tint < 0 ? light * (1 + tint) : light + (1 - light) * tint
        let saturation = spread == 0 ? 0 : spread / (1 - abs(2 * light - 1))
        let newSpread = saturation * (1 - abs(2 * new - 1)), low = new - newSpread / 2
        let changed = parts.map { part in
            let share = spread == 0 ? 0 : (part - least) / spread
            return UInt32((min(max(low + share * newSpread, 0), 1) * 255).rounded())
        }
        return changed[0] << 16 | changed[1] << 8 | changed[2]
    }
}
