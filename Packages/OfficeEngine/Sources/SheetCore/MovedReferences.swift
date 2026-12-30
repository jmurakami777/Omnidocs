import FormulaCore
import OOXMLCore

extension XMLElement {
    /// Elements with a formula in them, in sheets, tables, and charts.
    private static let formulas: Set<String> = [
        "formula", "formula1", "formula2", "xm:f", "c:f", "f", "calculatedColumnFormula", "totalsRowFormula",
    ]

    /// The same element with every reference changed. Nil: the cells it was made for are gone.
    /// - Parameters:
    ///   - sheet: where the formulas inside stand.
    ///   - movesAreas: the element belongs to the sheet that changes, so that its own areas move as well.
    func moved(by change: ReferenceChange, in sheet: String, movesAreas: Bool) -> XMLElement? {
        var new = self
        if Self.formulas.contains(name) {
            let old = text, text = FormulaText.changed(old, in: sheet, by: change)
            if text != old { new.children = [.text(text)] }
            return new
        }
        if movesAreas {
            if name == "xm:sqref" {
                guard let areas = Self.moved(text, by: change, in: sheet) else { return nil }
                new.children = [.text(areas)]
                return new
            }
            for name in ["ref", "sqref"] {
                guard let old = self[name], old != "" else { continue }
                guard let areas = Self.moved(old, by: change, in: sheet) else { return nil }
                new[name] = areas
            }
            if name == "mergeCell", self["ref"] != new["ref"], new["ref"]?.contains(":") != true { return nil }
        }
        if name == "hyperlink", let place = self["location"] {
            new["location"] = FormulaText.changed(place, in: sheet, by: change)
        }
        var kept: [XMLNode] = [], count = 0, lost = false
        for child in children {
            guard case .element(let element) = child else {
                kept.append(child)
                continue
            }
            if let moved = element.moved(by: change, in: sheet, movesAreas: movesAreas) {
                kept.append(.element(moved))
                count += 1
            } else if element.name == "xm:sqref" {
                return nil
            } else {
                lost = true
            }
        }
        if lost {
            // An empty list of comments is allowed, a missing one is not.
            let canBeEmpty = ["worksheet", "ext", "extLst", "commentList", "ThreadedComments"].contains(name)
            if count == 0, !canBeEmpty { return nil }
            if new["count"] != nil { new["count"] = "\(count)" }
        }
        new.children = kept
        return new
    }

    /// Nil: nothing is left.
    private static func moved(_ areas: String, by change: ReferenceChange, in sheet: String) -> String? {
        let moved = areas.split(separator: " ").compactMap { area -> String? in
            guard let range = CellRange(String(area)) else { return String(area) }
            return FormulaText.changed(range, in: sheet, by: change)?.name
        }
        return moved.isEmpty ? nil : moved.joined(separator: " ")
    }
}

/// Drawings count the rows and columns themselves.
enum MovedDrawing {
    static func anchors(_ drawing: XMLElement, by change: ReferenceChange, in sheet: String) -> XMLElement {
        var new = drawing
        new.children = drawing.children.map { child in
            guard case .element(var anchor) = child, anchor["editAs"] != "absolute" else { return child }
            for name in ["xdr:from", "xdr:to"] {
                guard let corner = anchor.first(name) else { continue }
                anchor = anchor.setting(moved(corner, by: change, in: sheet))
            }
            return .element(anchor)
        }
        return new
    }

    private static func moved(_ corner: XMLElement, by change: ReferenceChange, in sheet: String) -> XMLElement {
        guard let row = corner.first("xdr:row").flatMap({ FileNumber.whole($0.text) }),
            let column = corner.first("xdr:col").flatMap({ FileNumber.whole($0.text) }) else { return corner }
        let cell = place(CellPosition(row: row, column: column), by: change, in: sheet)
        return corner.setting(XMLElement("xdr:row", [], [.text("\(cell.row)")]))
            .setting(XMLElement("xdr:col", [], [.text("\(cell.column)")]))
    }

    /// A cell that is gone stands for the one that has come to its place.
    static func place(_ cell: CellPosition, by change: ReferenceChange, in sheet: String) -> CellPosition {
        if let new = FormulaText.changed(CellRange(cell), in: sheet, by: change) { return new.start }
        guard case .deleted(let axis, let place, _, _) = change else { return cell }
        let isRow = axis == .rows
        return CellPosition(row: isRow ? place : cell.row, column: isRow ? cell.column : place)
    }

    /// The boxes of comments, in the old format for drawings.
    static func boxes(_ drawing: XMLElement, by change: ReferenceChange, in sheet: String) -> XMLElement {
        var new = drawing
        new.children = drawing.children.compactMap { child in
            guard case .element(let shape) = child, let data = shape.first("x:ClientData"),
                let row = data.first("x:Row").flatMap({ FileNumber.whole($0.text) }),
                let column = data.first("x:Column").flatMap({ FileNumber.whole($0.text) }) else { return child }
            let cell = CellRange(CellPosition(row: row, column: column))
            guard let moved = FormulaText.changed(cell, in: sheet, by: change)?.start else { return nil }
            var box = data.setting(XMLElement("x:Row", [], [.text("\(moved.row)")]))
                .setting(XMLElement("x:Column", [], [.text("\(moved.column)")]))
            // Left column, its rest, upper row, its rest, and the same for the other corner.
            var numbers = (box.first("x:Anchor")?.text ?? "").split(separator: ",").compactMap {
                FileNumber.whole($0.filter { !$0.isWhitespace })
            }
            if numbers.count == 8 {
                for (index, distance) in [(0, moved.column - column), (2, moved.row - row), (4, moved.column - column),
                    (6, moved.row - row)] { numbers[index] = max(0, numbers[index] + distance) }
                let text = numbers.map(String.init).joined(separator: ", ")
                box = box.setting(XMLElement("x:Anchor", [], [.text(text)]))
            }
            return .element(shape.setting(box))
        }
        return new
    }
}
