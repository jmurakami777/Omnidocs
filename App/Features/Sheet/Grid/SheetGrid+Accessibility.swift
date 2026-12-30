import FormulaCore
import SheetCore
import UIKit

/// The grid is only a picture for iOS, so it has to tell what is in it.
extension SheetGrid {
    /// More would make VoiceOver slow, and nobody sees so many on one screen.
    private static let mostElements = 600

    func makeElements() -> [Any] {
        guard let content else { return [] }
        var list: [SheetElement] = []
        for pane in [SheetGeometry.Pane.corner, .top, .left, .body] {
            guard let cells = geometry.cells(in: pane) else { continue }
            for row in cells.rows where content.shown.rows.size(of: row) > 0 {
                for column in cells.columns where content.shown.columns.size(of: column) > 0 {
                    if list.count >= Self.mostElements { return list }
                    let cell = CellPosition(row: row, column: column)
                    if let element = element(cell, pane, content) { list.append(element) }
                }
            }
        }
        return list + nameElements() + objectElements(content)
    }

    private func element(_ cell: CellPosition, _ pane: SheetGeometry.Pane, _ content: Content) -> SheetElement? {
        let shown = content.shown, merged = shown.merges.first { $0.contains(cell) }
        if let merged, merged.start != cell { return nil }
        guard let frame = geometry.frame(of: geometry.box(of: merged ?? CellRange(cell)), in: pane) else { return nil }
        let value = shown.sheet.grid[cell].map(shown.book.shown) ?? ""
        let element = SheetElement(self, frame, "cell.\(cell.name)") { [weak self] in self?.activate(cell) }
        element.accessibilityLabel = value.isEmpty ? cell.name : "\(cell.name), \(value)"
        element.accessibilityValue = value
        var traits: UIAccessibilityTraits = .button
        if content.selection.range.contains(cell) { traits.insert(.selected) }
        element.accessibilityTraits = traits
        if shown.sheet.comments[cell] != nil { element.accessibilityHint = "Has a comment" }
        return element
    }

    /// The first activation chooses a cell, the next one changes it.
    private func activate(_ cell: CellPosition) {
        if model.edit == nil, model.selection.active == cell {
            model.beginEditing()
            keyboard.open()
        } else {
            model.choose(cell)
            keyboard.takeFocus()
        }
    }

    private func nameElements() -> [SheetElement] {
        guard let cells = geometry.cells(in: .body), let content else { return [] }
        let body = geometry.frame(of: .body), origin = geometry.origin, model = model, sheet = content.shown.sheet
        let rows = 0...CellPosition.rows - 1, columns = 0...CellPosition.columns - 1
        var list: [SheetElement] = []
        func add(_ range: CellRange, _ frame: CGRect, _ name: String, _ id: String) {
            let element = SheetElement(self, frame, id) { model.choose(SheetSelection(range, in: sheet)) }
            element.accessibilityLabel = name
            element.accessibilityTraits = .button
            list.append(element)
        }
        for column in cells.columns where geometry.columns.size(of: column) > 0 {
            guard let box = geometry.frame(of: CellRange(CellPosition(row: cells.rows.lowerBound, column: column)))
            else { continue }
            let name = CellPosition.columnName(column)
            let frame = CGRect(x: box.minX, y: 0, width: box.width, height: origin.y).intersection(bounds)
            add(CellRange(rows: rows, columns: column...column), frame, "Column \(name)", "column.\(name)")
        }
        for row in cells.rows where geometry.rows.size(of: row) > 0 {
            let place = CellPosition(row: row, column: cells.columns.lowerBound)
            guard let box = geometry.frame(of: CellRange(place)), box.maxY > body.minY else { continue }
            let frame = CGRect(x: 0, y: box.minY, width: origin.x, height: box.height)
            add(CellRange(rows: row...row, columns: columns), frame, "Row \(row + 1)", "row.\(row + 1)")
        }
        return list
    }

    private func objectElements(_ content: Content) -> [SheetElement] {
        content.shown.objects.compactMap { object in
            guard let frame = frame(of: object, in: content.shown) else { return nil }
            let model = model
            let element = SheetElement(self, frame, "object.\(object.id)") { model.object = object.id }
            element.accessibilityLabel = switch object.content {
            case .chart: "Chart " + (content.shown.charts[object.id]?.title ?? "")
            case .picture: object.explanation ?? "Picture"
            case .other(let title): title
            }
            element.accessibilityTraits = [.button, .image]
            return element
        }
    }
}

/// Something in the grid that has no view of its own.
private final class SheetElement: UIAccessibilityElement {
    private let activate: @MainActor () -> Void

    init(_ grid: SheetGrid, _ frame: CGRect, _ identifier: String, activate: @escaping @MainActor () -> Void) {
        self.activate = activate
        super.init(accessibilityContainer: grid)
        accessibilityFrameInContainerSpace = frame
        accessibilityIdentifier = identifier
    }

    override func accessibilityActivate() -> Bool {
        activate()
        return true
    }
}
