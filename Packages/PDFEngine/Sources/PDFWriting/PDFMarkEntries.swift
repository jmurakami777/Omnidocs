import Foundation
import PDFCore

/// How the PDF standard writes a mark. The names are those of ISO 32000.
extension PDFMark {
    /// Nil for a mark of a kind that OmniDocs only deletes.
    func entries(date: PDFValue) -> [String: PDFValue]? {
        guard let own = ownEntries else { return nil }
        var entries: [String: PDFValue] = [
            "Type": .name("Annot"), "Rect": frame.value, "CA": .number(color.opacity), "M": date,
            // Marks belong on paper, too.
            "F": .integer(4),
        ]
        if case .text = content {} else { entries["C"] = .numbers([color.red, color.green, color.blue]) }
        if origin == nil { entries["NM"] = .text(id.uuidString) }
        return entries.merging(own) { $1 }
    }

    /// What other apps have written, and what no longer fits to a changed mark.
    static let outdated = ["AP", "AS", "BE", "Border", "DS", "IC", "RC", "RD", "AAPL:AKExtras"]

    private var ownEntries: [String: PDFValue]? {
        switch content {
        case .highlight(let areas): overText("Highlight", areas)
        case .underline(let areas): overText("Underline", areas)
        case .strikeout(let areas): overText("StrikeOut", areas)
        case .note(let text):
            // It keeps its size and stays upright.
            ["Subtype": .name("Text"), "Contents": .text(text), "Name": .name("Note"), "F": .integer(28)]
        case .text(let text, let size):
            [
                "Subtype": .name("FreeText"), "Contents": .text(text), "Rotate": .integer(turn), "Q": .integer(0),
                "DA": .plain("\(color.operators) /Helv \(PDFValue.number(size).syntax) Tf"), "BS": Self.border(0),
            ]
        case .rectangle: ["Subtype": .name("Square"), "BS": Self.border(lineWidth)]
        case .ellipse: ["Subtype": .name("Circle"), "BS": Self.border(lineWidth)]
        case .line(let start, let end, let hasArrow):
            [
                "Subtype": .name("Line"), "L": .points([area.point(at: start), area.point(at: end)]),
                "LE": .array([.name("None"), .name(hasArrow ? "OpenArrow" : "None")]), "BS": Self.border(lineWidth),
            ]
        case .drawing(let strokes):
            [
                "Subtype": .name("Ink"), "InkList": .array(strokes.map { .points($0.points.map(area.point)) }),
                "BS": Self.border(lineWidth),
            ]
        case .stamp(let text):
            [
                "Subtype": .name("Stamp"), "Subj": .text(Self.stampSubject), "Contents": .text(text),
                "Rotate": .integer(turn),
            ]
        case .cover, .other: nil
        }
    }

    /// The corners in the order that Acrobat uses: both upper ones, then both lower ones.
    private func overText(_ kind: String, _ areas: [PDFArea]) -> [String: PDFValue] {
        let points = areas.flatMap { area in
            let corners = area.corners(turn: turn)
            return [corners[3], corners[2], corners[0], corners[1]]
        }
        return ["Subtype": .name(kind), "QuadPoints": .points(points)]
    }

    private static func border(_ width: Double) -> PDFValue {
        .dictionary(["W": .number(width), "S": .name("S")])
    }
}

extension PDFColor {
    var operators: String {
        [red, green, blue].map { PDFValue.number($0).syntax }.joined(separator: " ") + " rg"
    }
}

extension PDFArea {
    var value: PDFValue { .numbers([x, y, right, top]) }
}

extension PDFValue {
    static func points(_ points: [PDFPoint]) -> PDFValue { .numbers(points.flatMap { [$0.x, $0.y] }) }

    /// Operators and dates. They contain only plain letters.
    static func plain(_ text: String) -> PDFValue { .bytes(text) }

    /// Such as "D:20261230101500+09'00'".
    static func date(_ date: Date, zone: TimeZone = .current) -> PDFValue {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "'D:'yyyyMMddHHmmss"
        let minutes = zone.secondsFromGMT(for: date) / 60
        let offset = String(format: "%@%02d'%02d'", minutes < 0 ? "-" : "+", abs(minutes) / 60, abs(minutes) % 60)
        return .plain(formatter.string(from: date) + offset)
    }
}
