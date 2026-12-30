import Foundation
import OOXMLCore

/// Words that are different on each slide and each day.
struct SlideFields: Sendable {
    var number: Int?
    var today: Date?

    /// Nil: what the file says is right.
    func text(_ kind: String, language: String?) -> String? {
        if kind == "slidenum" { return number.map(String.init) }
        guard let today, let format = kind.wholeMatch(of: /datetime(\d*)/)?.1 else { return nil }
        // The others show the time as well.
        guard let format = Int(format), format < 8 else { return nil }
        let style = Date.FormatStyle(
            date: format == 1 ? .numeric : .long, time: .omitted, locale: language.map(Locale.init) ?? .current
        )
        return today.formatted(style)
    }
}

/// Reads the text of a shape or a cell with its final look.
struct TextReader {
    /// Where the look comes from, the most general one first: `a:lstStyle` and similar lists with nine levels.
    var lists: [XMLElement]
    /// Between the general lists and those of the shape: the letters of its style.
    var letters: ((inout SlideRunLook) -> Void)?
    let theme: SlideTheme
    let reader: LookReader
    var fields = SlideFields()

    /// - Parameter bodies: `a:bodyPr` of the master, of the layout and of the shape.
    func text(_ xml: XMLElement, bodies: [XMLElement?] = []) -> SlideText {
        var text = SlideText()
        for body in bodies + [xml.first("a:bodyPr")] { Self.apply(body, to: &text) }
        let own = xml.first("a:lstStyle")
        // Numbers go on as long as the lists beside them have the same kind.
        var counts = [(kind: String, count: Int)](repeating: ("", 0), count: 9)
        text.paragraphs = xml.all("a:p").map { paragraph in
            let level = min(max(paragraph.first("a:pPr")?["lvl"].flatMap { Int($0) } ?? 0, 0), 8)
            let look = look(level: level, own: own, paragraph.first("a:pPr"))
            return self.paragraph(paragraph, look, level, &counts)
        }
        return text
    }

    private func look(level: Int, own: XMLElement?, _ paragraph: XMLElement?) -> TextLook {
        var look = TextLook(theme: theme)
        for list in lists {
            look.apply(paragraph: list.first("a:defPPr"), reader)
            look.apply(paragraph: list.first("a:lvl\(level + 1)pPr"), reader)
        }
        letters?(&look.run)
        look.apply(paragraph: own?.first("a:defPPr"), reader)
        look.apply(paragraph: own?.first("a:lvl\(level + 1)pPr"), reader)
        look.apply(paragraph: paragraph, reader)
        return look
    }

    private func paragraph(
        _ xml: XMLElement, _ look: TextLook, _ level: Int, _ counts: inout [(kind: String, count: Int)]
    ) -> SlideParagraph {
        var paragraph = look.paragraph
        paragraph.level = level
        paragraph.runs = xml.elements.compactMap { run($0, look.run) }
        paragraph.endLook = self.look(xml.first("a:endParaRPr"), look.run)
        for deeper in (level + 1)..<max(level + 1, 9) { counts[deeper] = ("", 0) }
        let isEmpty = paragraph.runs.allSatisfy(\.text.isEmpty)
        guard let kind = look.numberKind else {
            if !isEmpty { counts[level] = ("", 0) }
            paragraph.bullet = isEmpty ? nil : look.bullet(first: paragraph.runs[0].look, number: 0)
            return paragraph
        }
        if isEmpty { return paragraph }
        counts[level] = (kind, counts[level].kind == kind ? counts[level].count + 1 : 0)
        paragraph.bullet = look.bullet(
            first: paragraph.runs[0].look, number: look.firstNumber + counts[level].count
        )
        return paragraph
    }

    private func look(_ xml: XMLElement?, _ usual: SlideRunLook) -> SlideRunLook {
        var look = usual
        TextLook.apply(xml, to: &look, theme, reader)
        return look
    }

    private func run(_ xml: XMLElement, _ usual: SlideRunLook) -> SlideRun? {
        let look = look(xml.first("a:rPr"), usual)
        switch xml.name {
        case "a:r": return SlideRun(text: xml.first("a:t")?.text ?? "", look: look)
        case "a:br": return SlideRun(text: "\n", look: look, kind: .line)
        case "a:fld":
            let saved = xml.first("a:t")?.text ?? "", kind = xml["type"] ?? ""
            let text = fields.text(kind, language: xml.first("a:rPr")?["lang"]) ?? saved
            return SlideRun(text: text, look: look, kind: .field(kind))
        default: return nil
        }
    }

    // MARK: The frame around the text

    static func apply(_ xml: XMLElement?, to text: inout SlideText) {
        guard let xml else { return }
        text.insets.left = Length.read(xml["lIns"]) ?? text.insets.left
        text.insets.top = Length.read(xml["tIns"]) ?? text.insets.top
        text.insets.right = Length.read(xml["rIns"]) ?? text.insets.right
        text.insets.bottom = Length.read(xml["bIns"]) ?? text.insets.bottom
        text.anchor = xml["anchor"].map { SlideText.Anchor(rawValue: $0) ?? .top } ?? text.anchor
        text.isCentered = xml["anchorCtr"].map { ["1", "true"].contains($0) } ?? text.isCentered
        text.wraps = xml["wrap"].map { $0 != "none" } ?? text.wraps
        switch xml["vert"] {
        case "vert270": text.direction = .up
        case nil: break
        case "horz": text.direction = .normal
        default: text.direction = .down
        }
        if xml.first("a:noAutofit") != nil { text.fit = .none }
        if xml.first("a:spAutoFit") != nil { text.fit = .grows }
        if let fit = xml.first("a:normAutofit") {
            text.fit = .smaller(
                scale: Percent.read(fit["fontScale"]) ?? 1, lines: 1 - (Percent.read(fit["lnSpcReduction"]) ?? 0)
            )
        }
    }
}
