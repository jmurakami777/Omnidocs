#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// The outlines of a shape, and where its text belongs.
struct ShapeGeometry: Equatable, Sendable {
    var paths: [SlidePath]
    /// In points from the upper left corner of the shape.
    var text: CGRect
    /// The app does not know this shape and shows a rectangle.
    var isReplaced = false

    private static let unit = CGSize(width: 1 / 12_700.0, height: 1 / 12_700.0)

    static func rectangle(_ size: CGSize) -> ShapeGeometry {
        var pen = PathPen(scale: CGSize(width: 1, height: 1))
        pen.move(.zero)
        pen.line(CGPoint(x: size.width, y: 0))
        pen.line(CGPoint(x: size.width, y: size.height))
        pen.line(CGPoint(x: 0, y: size.height))
        pen.close()
        return ShapeGeometry(paths: [pen.path], text: CGRect(origin: .zero, size: size))
    }

    /// - Parameters:
    ///   - properties: `p:spPr`.
    ///   - size: in points.
    /// - Returns: nil when the shape has no form of its own.
    init?(_ properties: XMLElement?, size: CGSize) {
        if let own = properties?.first("a:custGeom") {
            self.init(custom: own, size: size)
        } else if let preset = properties?.first("a:prstGeom"), let name = preset["prst"] {
            var changes: [String: String] = [:]
            for guide in preset.first("a:avLst")?.all("a:gd") ?? [] {
                if let name = guide["name"], let formula = guide["fmla"] { changes[name] = formula }
            }
            self.init(preset: name, changes, size: size)
        } else {
            return nil
        }
    }

    private init(paths: [SlidePath], text: CGRect) {
        self.paths = paths
        self.text = text
    }

    private static func formulas(for size: CGSize) -> ShapeFormulas {
        ShapeFormulas(size: CGSize(width: size.width * 12_700, height: size.height * 12_700))
    }

    private static func rect(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> CGRect {
        CGRect(
            x: min(left, right) / 12_700, y: min(top, bottom) / 12_700, width: abs(right - left) / 12_700,
            height: abs(bottom - top) / 12_700
        )
    }

    // MARK: Shapes that somebody has drawn

    private init(custom xml: XMLElement, size: CGSize) {
        var formulas = Self.formulas(for: size)
        for list in ["a:avLst", "a:gdLst"] {
            for guide in xml.first(list)?.all("a:gd") ?? [] {
                formulas.set(guide["name"] ?? "", guide["fmla"] ?? "")
            }
        }
        paths = (xml.first("a:pathLst")?.all("a:path") ?? []).map { Self.path($0, formulas, size) }
        text = xml.first("a:rect").map { rect in
            Self.rect(
                formulas.value(rect["l"]), formulas.value(rect["t"]), formulas.value(rect["r"]),
                formulas.value(rect["b"])
            )
        } ?? CGRect(origin: .zero, size: size)
    }

    private static func path(_ xml: XMLElement, _ formulas: ShapeFormulas, _ size: CGSize) -> SlidePath {
        func scale(_ own: String?, _ length: Double) -> Double {
            guard let own = own.flatMap({ FileNumber.decimal($0) }), own > 0 else { return 1 / 12_700 }
            return length / own
        }
        var pen = PathPen(
            scale: CGSize(width: scale(xml["w"], size.width), height: scale(xml["h"], size.height)),
            shade: xml["fill"].flatMap(SlidePath.Shade.init) ?? .norm, hasLine: !["0", "false"].contains(xml["stroke"])
        )
        for step in xml.elements {
            let points = step.all("a:pt").map { formulas.point($0["x"], $0["y"]) }
            switch step.name {
            case "a:moveTo": if let point = points.first { pen.move(point) }
            case "a:lnTo": if let point = points.first { pen.line(point) }
            case "a:cubicBezTo": if points.count > 2 { pen.curve(points[0], points[1], to: points[2]) }
            case "a:quadBezTo": if points.count > 1 { pen.curve(points[0], to: points[1]) }
            case "a:arcTo":
                pen.arc(
                    width: formulas.value(step["wR"]), height: formulas.value(step["hR"]),
                    from: formulas.value(step["stAng"]), by: formulas.value(step["swAng"])
                )
            case "a:close": pen.close()
            default: break
            }
        }
        return pen.path
    }

    // MARK: Shapes with a name

    init(preset name: String, _ changes: [String: String], size: CGSize) {
        guard let shape = ShapePresets.shape(name) else {
            self = Self.rectangle(size)
            isReplaced = true
            return
        }
        var formulas = Self.formulas(for: size)
        for (name, value) in shape.numbers { formulas.set(name, changes[name] ?? "val \(value)") }
        for (name, formula) in shape.formulas { formulas.set(name, formula) }
        paths = shape.paths.map { Self.path($0, formulas, size) }
        let sides = shape.text.map(formulas.value)
        text = sides.count == 4 ? Self.rect(sides[0], sides[1], sides[2], sides[3]) : CGRect(origin: .zero, size: size)
    }

    private static func path(_ text: Substring, _ formulas: ShapeFormulas, _ size: CGSize) -> SlidePath {
        var words = text.split(separator: " ")[...], shade = SlidePath.Shade.norm, hasLine = true, scale = unit
        // In front of the first step: how the outline is painted.
        while let word = words.first, word != "M" {
            words.removeFirst()
            switch word {
            case "noline": hasLine = false
            case "size":
                // The numbers that follow belong to a paper with this size.
                let numbers = words.prefix(2).map(formulas.value)
                words = words.dropFirst(2)
                scale = CGSize(width: size.width / numbers[0], height: size.height / numbers[1])
            default: shade = SlidePath.Shade(rawValue: String(word)) ?? .norm
            }
        }
        var pen = PathPen(scale: scale, shade: shade, hasLine: hasLine), step = Substring("M")
        func take(_ count: Int) -> [Double] {
            defer { words = words.dropFirst(count) }
            return words.prefix(count).map(formulas.value)
        }
        while let word = words.first {
            if ["M", "L", "C", "Q", "A", "Z"].contains(word) {
                step = word
                words.removeFirst()
                if step == "Z" { pen.close() }
                continue
            }
            let needed = step == "A" || step == "Q" ? 4 : step == "C" ? 6 : 2
            guard step != "Z", words.count >= needed else { break }
            let numbers = take(needed), points = stride(from: 0, to: needed, by: 2).map {
                CGPoint(x: numbers[$0], y: numbers[$0 + 1])
            }
            switch step {
            case "M": pen.move(points[0])
            case "L": pen.line(points[0])
            case "Q": pen.curve(points[0], to: points[1])
            case "C": pen.curve(points[0], points[1], to: points[2])
            default: pen.arc(width: numbers[0], height: numbers[1], from: numbers[2], by: numbers[3])
            }
        }
        return pen.path
    }
}
