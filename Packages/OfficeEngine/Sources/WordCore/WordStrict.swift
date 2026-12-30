import Foundation
import OOXMLCore

/// Lengths in a Word file. Usually they are twentieths of a point. Files in the strict format have units: "36pt".
enum WordLength {
    private static let units: [String: Double] = [
        "pt": 20, "pc": 240, "pi": 240, "in": 1440, "cm": 1440 / 2.54, "mm": 144 / 2.54,
    ]

    static func twips(_ text: String?) -> Double? {
        guard let text else { return nil }
        let number = units[String(text.suffix(2))].map { unit in Double(text.dropLast(2)).map { $0 * unit } }
        guard let twips = number ?? Double(text), twips.isFinite else { return nil }
        return twips
    }

    static func points(_ text: String?) -> Double? { twips(text).map { $0 / 20 } }
}

extension XMLElement {
    private static let sides = ["w:left": "w:start", "w:right": "w:end"]

    /// The strict format has other names for left and right, and Word does not understand the usual ones there.
    var inStrictWords: XMLElement {
        var copy = self
        switch name {
        case "w:ind":
            copy.attributes = attributes.map { XMLAttribute(Self.sides[$0.name] ?? $0.name, $0.value) }
        case "w:jc", "w:lvlJc":
            guard let side = self["w:val"], let other = Self.sides["w:" + side] else { break }
            copy["w:val"] = String(other.dropFirst(2))
        case "w:tblLook": copy["w:val"] = nil
        default: break
        }
        let hasSides = ["w:tblBorders", "w:tcBorders", "w:tblCellMar", "w:tcMar"].contains(name)
        copy.children = children.map { child in
            guard case .element(let element) = child else { return child }
            var new = element.inStrictWords
            if hasSides, let other = Self.sides[element.name] { new = XMLElement(other, new.attributes, new.children) }
            return .element(new)
        }
        return copy
    }
}
