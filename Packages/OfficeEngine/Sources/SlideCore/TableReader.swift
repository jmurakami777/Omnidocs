import Foundation
import OOXMLCore

/// Reads a table with the style that it names.
struct TableReader {
    let items: ItemReader
    /// By their long names in braces.
    let styles: [String: XMLElement]

    /// Which special rows and columns a table has.
    private struct Parts {
        let table: XMLElement
        let rows, columns: Int

        private func has(_ name: String) -> Bool { ["1", "true"].contains(table.first("a:tblPr")?[name]) }

        /// The parts of the style for a cell, the most special one last.
        func names(row: Int, column: Int) -> [String] {
            var names = ["a:wholeTbl"]
            let first = has("firstRow"), left = has("firstCol")
            if has("bandRow") { names.append((row - (first ? 1 : 0)) % 2 == 0 ? "a:band1H" : "a:band2H") }
            if has("bandCol") { names.append((column - (left ? 1 : 0)) % 2 == 0 ? "a:band1V" : "a:band2V") }
            if left, column == 0 { names.append("a:firstCol") }
            if has("lastCol"), column == columns - 1 { names.append("a:lastCol") }
            if first, row == 0 { names.append("a:firstRow") }
            if has("lastRow"), row == rows - 1 { names.append("a:lastRow") }
            return names
        }
    }

    func table(_ xml: XMLElement) -> SlideTable {
        let columns = (xml.first("a:tblGrid")?.all("a:gridCol") ?? []).map { Length.read($0["w"]) ?? 0 }
        let rows = xml.all("a:tr"), style = xml.first("a:tblPr")?.first("a:tableStyleId").flatMap { styles[$0.text] }
        let parts = Parts(table: xml, rows: rows.count, columns: columns.count)
        let cells = rows.enumerated().map { row, line in
            line.all("a:tc").enumerated().map { column, cell in
                let looks = parts.names(row: row, column: column).compactMap { style?.first($0) }
                return self.cell(cell, looks, isFirst: (row == 0, column == 0),
                                 isLast: (row == rows.count - 1, column == columns.count - 1))
            }
        }
        return SlideTable(columns: columns, rows: rows.map { Length.read($0["h"]) ?? 0 }, cells: cells)
    }

    private func cell(
        _ xml: XMLElement, _ looks: [XMLElement], isFirst: (row: Bool, column: Bool), isLast: (row: Bool, column: Bool)
    ) -> SlideTable.Cell {
        let own = xml.first("a:tcPr"), reader = items.context.reader
        var lines: [String: SlideLine?] = [:], fill = SlideFill.none
        for look in looks {
            let style = look.first("a:tcStyle"), borders = style?.first("a:tcBdr")
            fill = self.fill(style) ?? fill
            for (side, name) in [("L", "a:left"), ("R", "a:right"), ("T", "a:top"), ("B", "a:bottom")] {
                // Between two cells of the same part, the inner lines count.
                let isOuter = ["L": isFirst.column, "R": isLast.column, "T": isFirst.row, "B": isLast.row][side] == true
                let inner = side == "L" || side == "R" ? "a:insideV" : "a:insideH"
                let isWhole = look.name == "a:wholeTbl"
                let line = isWhole && !isOuter ? borders?.first(inner) : borders?.first(name)
                if let line { lines[side] = self.line(line) }
            }
        }
        for side in ["L", "R", "T", "B"] {
            if let line = own?.first("a:ln" + side) { lines[side] = reader.line(line) }
        }
        let span = (columns: xml["gridSpan"].flatMap { Int($0) } ?? 1, rows: xml["rowSpan"].flatMap { Int($0) } ?? 1)
        return SlideTable.Cell(
            text: text(xml, own, looks), fill: reader.fill(in: own) ?? fill, left: lines["L"] ?? nil,
            top: lines["T"] ?? nil, right: lines["R"] ?? nil, bottom: lines["B"] ?? nil,
            columns: max(span.columns, 1), rows: max(span.rows, 1),
            isCovered: ["1", "true"].contains(xml["hMerge"]) || ["1", "true"].contains(xml["vMerge"])
        )
    }

    private func fill(_ style: XMLElement?) -> SlideFill? {
        if let fill = style?.first("a:fill") { return items.context.reader.fill(in: fill) }
        guard let reference = style?.first("a:fillRef"), let index = reference["idx"].flatMap({ Int($0) }) else {
            return nil
        }
        let reader = items.context.themeReader(items.context.colors.color(in: reference))
        return items.context.theme.fill(index).flatMap { reader.fill($0) }
    }

    private func line(_ xml: XMLElement) -> SlideLine? {
        if let line = xml.first("a:ln") { return items.context.reader.line(line) }
        guard let reference = xml.first("a:lnRef"), let index = reference["idx"].flatMap({ Int($0) }) else {
            return nil
        }
        let reader = items.context.themeReader(items.context.colors.color(in: reference))
        return reader.line(items.context.theme.line(index))
    }

    private func text(_ xml: XMLElement, _ own: XMLElement?, _ looks: [XMLElement]) -> SlideText {
        var reader = items.textReader(nil)
        let colors = items.context.colors, theme = items.context.theme
        let styles = looks.compactMap { $0.first("a:tcTxStyle") }
        reader.letters = { look in
            for style in styles {
                if let bold = style["b"] { look.isBold = bold == "on" }
                if let italic = style["i"] { look.isItalic = italic == "on" }
                let usual = style.first("a:fontRef").flatMap { colors.color(in: $0) }
                let direct = style.elements.lazy.filter { $0.name != "a:fontRef" }.compactMap(colors.color).first
                if let color = direct ?? usual { look.color = color }
                if let font = style.first("a:fontRef")?["idx"] {
                    look.font = font == "major" ? theme.major.latin : theme.minor.latin
                }
            }
        }
        var text = xml.first("a:txBody").map { reader.text($0) } ?? SlideText()
        text.insets = Edges(
            left: Length.read(own?["marL"]) ?? 7.2, top: Length.read(own?["marT"]) ?? 3.6,
            right: Length.read(own?["marR"]) ?? 7.2, bottom: Length.read(own?["marB"]) ?? 3.6
        )
        text.anchor = own?["anchor"].flatMap(SlideText.Anchor.init) ?? .top
        text.direction = own?["vert"] == "vert270" ? .up : ["vert", "eaVert"].contains(own?["vert"]) ? .down : .normal
        return text
    }
}
