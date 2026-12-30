import Foundation
import OOXMLCore

/// A color as it is shown.
public struct SlideColor: Hashable, Sendable {
    /// Red, green and blue, 8 bits each.
    public var rgb: UInt32
    public var opacity: Double

    public init(_ rgb: UInt32, opacity: Double = 1) {
        self.rgb = rgb
        self.opacity = opacity
    }

    public static let black = SlideColor(0x000000)
    public static let white = SlideColor(0xFFFFFF)

    fileprivate var parts: [Double] { [rgb >> 16 & 0xFF, rgb >> 8 & 0xFF, rgb & 0xFF].map { Double($0) / 255 } }

    fileprivate init(_ parts: [Double], _ opacity: Double) {
        let numbers = parts.map { UInt32((min(max($0, 0), 1) * 255).rounded()) }
        self.init(numbers[0] << 16 | numbers[1] << 8 | numbers[2], opacity: opacity)
    }

    /// Between this color and another one.
    public func mixed(with other: SlideColor, share: Double) -> SlideColor {
        let mixed = zip(parts, other.parts).map { $0 * (1 - share) + $1 * share }
        return SlideColor(mixed, opacity * (1 - share) + other.opacity * share)
    }
}

/// What the names of colors mean on one slide.
struct ColorNames: Sendable {
    /// "accent1" and so on.
    let theme: [String: UInt32]
    /// The theme has names such as "dk1", slides say "tx1".
    var map: [String: String]
    /// For the styles of a theme, which are made for any color.
    var placeholder: SlideColor?

    static let usualMap = [
        "bg1": "lt1", "tx1": "dk1", "bg2": "lt2", "tx2": "dk2", "accent1": "accent1", "accent2": "accent2",
        "accent3": "accent3", "accent4": "accent4", "accent5": "accent5", "accent6": "accent6", "hlink": "hlink",
        "folHlink": "folHlink",
    ]

    init(theme: [String: UInt32], map: [String: String] = Self.usualMap) {
        self.theme = theme
        self.map = map
    }

    func with(_ placeholder: SlideColor?) -> ColorNames {
        var copy = self
        copy.placeholder = placeholder
        return copy
    }

    /// Such as "accent1".
    func named(_ name: String) -> SlideColor? { color(XMLElement("a:schemeClr", ["val": name])) }

    /// The first color inside of an element, such as `a:solidFill`.
    func color(in parent: XMLElement?) -> SlideColor? {
        parent?.elements.lazy.compactMap(color).first
    }

    func color(_ xml: XMLElement) -> SlideColor? {
        guard let start = start(xml) else { return nil }
        return xml.elements.reduce(start) { ColorChange.apply($1, to: $0) }
    }

    private func start(_ xml: XMLElement) -> SlideColor? {
        switch xml.name {
        case "a:srgbClr": return xml["val"].flatMap { UInt32($0, radix: 16) }.map { SlideColor($0) }
        case "a:sysClr":
            let usual: UInt32 = xml["val"] == "window" ? 0xFFFFFF : 0x000000
            return SlideColor(xml["lastClr"].flatMap { UInt32($0, radix: 16) } ?? usual)
        case "a:schemeClr":
            guard let name = xml["val"] else { return nil }
            if name == "phClr" { return placeholder }
            return (theme[map[name] ?? name] ?? theme[name]).map { SlideColor($0) }
        case "a:prstClr": return xml["val"].flatMap { Self.named[$0] }.map { SlideColor($0) }
        case "a:scrgbClr":
            let parts = ["r", "g", "b"].map { ColorChange.curved(Percent.read(xml[$0]) ?? 0) }
            return SlideColor(parts, 1)
        case "a:hslClr":
            let hue = (xml.decimal("hue") ?? 0) / 21_600_000
            return HueColor(
                hue: hue, saturation: Percent.read(xml["sat"]) ?? 0, light: Percent.read(xml["lum"]) ?? 0
            ).color(opacity: 1)
        default: return nil
        }
    }

    /// The names that people use in practice.
    private static let named: [String: UInt32] = [
        "black": 0x000000, "white": 0xFFFFFF, "red": 0xFF0000, "green": 0x008000, "blue": 0x0000FF,
        "yellow": 0xFFFF00, "cyan": 0x00FFFF, "magenta": 0xFF00FF, "gray": 0x808080, "grey": 0x808080,
        "ltGray": 0xD3D3D3, "lightGray": 0xD3D3D3, "dkGray": 0xA9A9A9, "darkGray": 0xA9A9A9, "silver": 0xC0C0C0,
        "orange": 0xFFA500, "purple": 0x800080, "brown": 0xA52A2A, "pink": 0xFFC0CB, "navy": 0x000080,
        "teal": 0x008080, "olive": 0x808000, "maroon": 0x800000, "lime": 0x00FF00, "gold": 0xFFD700,
        "dkBlue": 0x00008B, "darkBlue": 0x00008B, "dkRed": 0x8B0000, "darkRed": 0x8B0000, "dkGreen": 0x006400,
        "darkGreen": 0x006400, "ltBlue": 0xADD8E6, "lightBlue": 0xADD8E6,
    ]
}

/// "50000" and "50%" both stand for a half.
enum Percent {
    static func read(_ text: String?) -> Double? {
        guard let text else { return nil }
        if text.hasSuffix("%") { return FileNumber.decimal(text.dropLast()).map { $0 / 100 } }
        return FileNumber.decimal(text).map { $0 / 100_000 }
    }

    static func write(_ share: Double) -> String { FileNumber.text(share * 100_000) }
}

/// Lighter, darker, stronger, thinner.
private enum ColorChange {
    static func apply(_ change: XMLElement, to color: SlideColor) -> SlideColor {
        guard let value = Percent.read(change["val"]) else {
            return change.name == "a:gray" ? gray(color) : change.name == "a:inv" ? inverted(color) : color
        }
        var color = color
        switch change.name {
        case "a:alpha": color.opacity = min(max(value, 0), 1)
        case "a:alphaMod": color.opacity = min(max(color.opacity * value, 0), 1)
        case "a:alphaOff": color.opacity = min(max(color.opacity + value, 0), 1)
        case "a:tint": color = linear(color) { $0 * value + (1 - value) }
        case "a:shade": color = linear(color) { $0 * value }
        default: return hue(change.name, value, color)
        }
        return color
    }

    private static func hue(_ name: String, _ value: Double, _ color: SlideColor) -> SlideColor {
        var hue = HueColor(color)
        switch name {
        case "a:lumMod": hue.light *= value
        case "a:lumOff": hue.light += value
        case "a:lum": hue.light = value
        case "a:satMod": hue.saturation *= value
        case "a:satOff": hue.saturation += value
        case "a:sat": hue.saturation = value
        case "a:hueMod": hue.hue *= value
        // 60,000 for each degree.
        case "a:hueOff": hue.hue += value * 100_000 / 21_600_000
        case "a:hue": hue.hue = value * 100_000 / 21_600_000
        default: return color
        }
        return hue.color(opacity: color.opacity)
    }

    /// Office mixes with black and white in light, and not in the numbers of the screen.
    private static func linear(_ color: SlideColor, _ change: (Double) -> Double) -> SlideColor {
        SlideColor(color.parts.map { part in
            let light = part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
            return curved(change(light))
        }, color.opacity)
    }

    static func curved(_ light: Double) -> Double {
        let light = min(max(light, 0), 1)
        return light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055
    }

    private static func gray(_ color: SlideColor) -> SlideColor {
        let parts = color.parts, light = parts[0] * 0.2126 + parts[1] * 0.7152 + parts[2] * 0.0722
        return SlideColor([light, light, light], color.opacity)
    }

    private static func inverted(_ color: SlideColor) -> SlideColor {
        SlideColor(color.parts.map { 1 - $0 }, color.opacity)
    }
}

/// All three from 0 to 1.
private struct HueColor {
    var hue, saturation, light: Double

    init(hue: Double, saturation: Double, light: Double) {
        (self.hue, self.saturation, self.light) = (hue, saturation, light)
    }

    init(_ color: SlideColor) {
        let parts = color.parts, most = max(parts[0], parts[1], parts[2]), least = min(parts[0], parts[1], parts[2])
        let spread = most - least
        light = (most + least) / 2
        saturation = spread == 0 ? 0 : spread / (1 - abs(2 * light - 1))
        if spread == 0 {
            hue = 0
        } else if most == parts[0] {
            hue = ((parts[1] - parts[2]) / spread + 6).truncatingRemainder(dividingBy: 6) / 6
        } else if most == parts[1] {
            hue = ((parts[2] - parts[0]) / spread + 2) / 6
        } else {
            hue = ((parts[0] - parts[1]) / spread + 4) / 6
        }
    }

    func color(opacity: Double) -> SlideColor {
        let saturation = min(max(saturation, 0), 1), light = min(max(light, 0), 1)
        let place = (hue - hue.rounded(.down)) * 6, spread = (1 - abs(2 * light - 1)) * saturation
        let second = spread * (1 - abs(place.truncatingRemainder(dividingBy: 2) - 1)), low = light - spread / 2
        let parts: [Double] = switch place {
        case ..<1: [spread, second, 0]
        case ..<2: [second, spread, 0]
        case ..<3: [0, spread, second]
        case ..<4: [0, second, spread]
        case ..<5: [second, 0, spread]
        default: [spread, 0, second]
        }
        return SlideColor(parts.map { $0 + low }, opacity)
    }
}
