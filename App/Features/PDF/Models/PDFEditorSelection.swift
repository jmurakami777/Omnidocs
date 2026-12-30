import PDFCore

/// Changing what already stands on the page.
extension PDFEditor {
    // MARK: Finding

    /// Those of the file that are still there, and on top of them what is new or changed.
    func marks(on page: PDFPageID) -> [PDFMark] {
        let old = contents.marks.filter { mark in
            mark.page == page && !(mark.origin.map(changes.removed.contains) ?? false)
        }
        return old + changes.marks.filter { $0.page == page }
    }

    /// The uppermost mark at a place.
    func mark(at point: PDFPoint, on page: PDFPageID, tolerance: Double) -> PDFMark? {
        marks(on: page).last { $0.isHit(at: point, tolerance: tolerance) }
    }

    /// How many areas are marked, but not blacked out yet.
    var coverCount: Int { changes.covers.values.reduce(0) { $0 + $1.count } }

    func erase(at point: PDFPoint, on page: PDFPageID, tolerance: Double) {
        if let mark = mark(at: point, on: page, tolerance: tolerance) { delete(mark) }
    }

    // MARK: Style

    /// Of the selected mark, or of the next one.
    var style: PDFTool.Style {
        if let selection {
            if case .text(_, let size) = selection.content { return PDFTool.Style(color: selection.color, size: size) }
            return PDFTool.Style(color: selection.color, size: selection.lineWidth)
        }
        return preferences.style(of: tool ?? .select)
    }

    func setColor(_ color: PDFColor) {
        if let selection { return change(changes.setting(selection.with(color: color))) }
        if let tool { preferences.setStyle(PDFTool.Style(color: color, size: style.size), of: tool) }
    }

    func setSize(_ size: Double) {
        guard let selection else {
            if let tool { preferences.setStyle(PDFTool.Style(color: style.color, size: size), of: tool) }
            return
        }
        if case .text(let text, _) = selection.content {
            let area = area(of: text, size: size, like: selection)
            change(changes.setting(selection.with(textSize: size).with(area: area)))
        } else {
            change(changes.setting(selection.with(lineWidth: size)))
        }
    }

    // MARK: The selected mark

    func duplicateSelection() {
        guard let selection, selection.canMove else { return }
        let copy = selection.duplicate(inside: page(selection.page).area)
        change(changes.setting(copy))
        select(copy)
    }

    func deleteSelection() {
        if let selection { delete(selection) }
    }

    // MARK: Buttons in a form

    /// A checkbox changes, a radio button is chosen. False for everything that needs more than a touch.
    func press(_ field: PDFField, at place: PDFField.Place) -> Bool {
        guard field.canFill, let choice = place.choice else { return false }
        switch field.kind {
        case .checkbox: fill(field, with: .choice(value(of: field).isChosen(choice) ? nil : choice))
        case .radio: fill(field, with: .choice(choice))
        default: return false
        }
        return true
    }
}
