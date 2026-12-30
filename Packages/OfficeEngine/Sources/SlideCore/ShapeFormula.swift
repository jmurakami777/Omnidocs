#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// Calculates the points of a shape. A shape has numbers that the user can move, and formulas with names.
struct ShapeFormulas {
    private static let farthest = 1e12
    private var values: [String: Double]

    /// - Parameter size: in 12,700ths of a point, as in the file.
    init(size: CGSize) {
        let (w, h) = (Double(size.width), Double(size.height)), short = min(w, h)
        values = [
            "l": 0, "t": 0, "r": w, "b": h, "w": w, "h": h, "hc": w / 2, "vc": h / 2, "ss": short, "ls": max(w, h),
            "cd2": 10_800_000, "cd4": 5_400_000, "cd8": 2_700_000, "3cd4": 16_200_000, "3cd8": 8_100_000,
            "5cd8": 13_500_000, "7cd8": 18_900_000,
        ]
        for part in [2, 3, 4, 5, 6, 8, 10, 12, 16, 32] {
            values["wd\(part)"] = w / Double(part)
            values["hd\(part)"] = h / Double(part)
            values["ssd\(part)"] = short / Double(part)
        }
    }

    func value(_ text: Substring) -> Double {
        values[String(text)] ?? FileNumber.decimal(text) ?? 0
    }

    func value(_ text: String?) -> Double { value(Substring(text ?? "")) }

    func point(_ x: String?, _ y: String?) -> CGPoint { CGPoint(x: value(x), y: value(y)) }

    /// Such as "*/ w adj 100000".
    mutating func set(_ name: String, _ formula: String) {
        let words = formula.split(separator: " ")
        guard let sign = words.first else { return }
        let numbers = words.dropFirst().map(value) + [0, 0, 0]
        let result = Self.calculate(sign, numbers[0], numbers[1], numbers[2])
        // Beyond this there is no slide, and pictures cannot be drawn with endless numbers.
        values[name] = result.isFinite ? min(max(result, -Self.farthest), Self.farthest) : 0
    }

    private static func calculate(_ sign: Substring, _ x: Double, _ y: Double, _ z: Double) -> Double {
        switch sign {
        case "val": x
        case "*/": z == 0 ? 0 : x * y / z
        case "+-": x + y - z
        case "+/": z == 0 ? 0 : (x + y) / z
        case "?:": x > 0 ? y : z
        case "abs": abs(x)
        case "max": max(x, y)
        case "min": min(x, y)
        case "pin": y < x ? x : min(y, z)
        case "mod": (x * x + y * y + z * z).squareRoot()
        case "sqrt": max(x, 0).squareRoot()
        case "sin": x * sin(radians(y))
        case "cos": x * cos(radians(y))
        case "tan": x * tan(radians(y))
        case "at2": atan2(y, x) * 180 / .pi * 60_000
        case "cat2": x * cos(atan2(z, y))
        case "sat2": x * sin(atan2(z, y))
        default: 0
        }
    }

    private static func radians(_ angle: Double) -> Double { angle / 60_000 * .pi / 180 }
}
