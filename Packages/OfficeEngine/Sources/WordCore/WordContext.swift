import Foundation
import OOXMLCore

/// What the readers have to know about the rest of the file.
struct WordContext: Sendable {
    let fonts: ThemeFonts
    let relationships: Relationships
    /// The comments that exist.
    let comments: Set<Int>
    /// Those with a beginning and an end inside of paragraphs. The others stay exactly as they are.
    let rangedComments: Set<Int>

    func address(of link: XMLElement) -> String? {
        let place = link["w:anchor"].map { "#" + $0 }
        guard let id = link["r:id"], let target = relationships[id], target.isExternal else { return place }
        return target.target + (place ?? "")
    }

    /// Nil when there is no picture in it that can be shown.
    func picture(in element: XMLElement, source: Int) -> WordPicture? {
        // The second version is for programs from before 2010.
        let element = element.name == "mc:AlternateContent" ? element.first("mc:Choice") ?? element : element
        if let drawing = element.descendants("wp:inline").first ?? element.descendants("wp:anchor").first {
            guard let picture = drawing.at("a:graphic", "a:graphicData", "pic:pic"),
                  let media = media(picture.at("pic:blipFill", "a:blip")?["r:embed"]) else { return nil }
            let size = drawing.first("wp:extent"), about = drawing.first("wp:docPr")
            return WordPicture(
                source: source, media: media, width: Self.points(emu: size?["cx"]),
                height: Self.points(emu: size?["cy"]), description: about?["descr"] ?? ""
            )
        }
        // The format from before 2007.
        guard let data = element.descendants("v:imagedata").first, let media = media(data["r:id"]),
              let shape = element.descendants("v:shape").first?["style"] else { return nil }
        return WordPicture(
            source: source, media: media, width: Self.length("width", in: shape),
            height: Self.length("height", in: shape), description: data["o:title"] ?? ""
        )
    }

    private func media(_ id: String?) -> String? { id.flatMap { relationships[$0]?.part?.path } }

    /// Drawings count in units of which 12,700 are one point.
    private static func points(emu: String?) -> Double { (emu.flatMap(FileNumber.decimal) ?? 0) / 12_700 }

    /// "width:160pt;height:50pt"
    private static func length(_ name: String, in style: String) -> Double {
        for rule in style.split(separator: ";") {
            let parts = rule.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, parts[0] == name else { continue }
            let number = Double(parts[1].prefix { $0.isNumber || $0 == "." }) ?? 0
            return parts[1].hasSuffix("in") ? number * 72 : number
        }
        return 0
    }
}

/// Old fonts have pictures in the place of letters. iOS has some of them, but not under the same number.
enum SymbolFonts {
    private static let letters: [UInt32: Character] = [
        0xF0B7: "•", 0xF0A7: "▪", 0xF0A8: "◻", 0xF06E: "■", 0xF06F: "□", 0xF071: "❑", 0xF072: "❒", 0xF076: "❖",
        0xF0D8: "➢", 0xF0E0: "→", 0xF0E8: "➔", 0xF0FC: "✓", 0xF0FB: "✗", 0xF0FE: "☑", 0xF0FD: "☒", 0xF02D: "–",
        0xF0B0: "°", 0xF0B1: "±", 0xF0B4: "×", 0xF0A3: "≤", 0xF0B3: "≥", 0xF0B9: "≠", 0xF061: "α", 0xF062: "β",
        0xF067: "γ", 0xF070: "π", 0xF053: "Σ", 0xF0D6: "√", 0xF0A5: "∞", 0xF04A: "☺", 0xF0AB: "★", 0xF028: "☎",
        0xF02A: "✉",
    ]

    /// The letter in `w:sym`.
    static func letter(_ symbol: XMLElement) -> String {
        guard let code = symbol["w:char"].flatMap({ UInt32($0, radix: 16) }) else { return "□" }
        return readable(Unicode.Scalar(code < 0xF000 ? code + 0xF000 : code).map(String.init) ?? "")
    }

    /// Replaces what only such a font can show.
    static func readable(_ text: String) -> String {
        String(text.map { character in
            guard let code = character.unicodeScalars.first?.value, (0xE000...0xF8FF).contains(code)
            else { return character }
            return letters[code] ?? "•"
        })
    }
}
