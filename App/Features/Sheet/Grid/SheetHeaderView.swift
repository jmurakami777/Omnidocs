import FormulaCore
import SheetCore
import UIKit

/// The names of the columns or the numbers of the rows.
final class SheetHeaderView: UIView {
    private let isColumns: Bool
    private var geometry: SheetGeometry?
    private var chosen: ClosedRange<Int>?
    /// A whole row or column is chosen.
    private var isWhole = false
    private static let edge = UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? 0x4A524D : 0xC6CCC4) }
    private static let mark = UIColor { UIColor(rgb: $0.userInterfaceStyle == .dark ? 0x86D9A0 : 0x1C7A3B) }

    init(isColumns: Bool) {
        self.isColumns = isColumns
        super.init(frame: .zero)
        backgroundColor = .secondarySystemBackground
        isUserInteractionEnabled = false
        contentMode = .redraw
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: SheetHeaderView, _) in
            view.setNeedsDisplay()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Lies at the edge of the grid, so its own points are those of the screen in one direction.
    func show(_ geometry: SheetGeometry, _ selection: SheetSelection) {
        let chosen = isColumns ? selection.range.columns : selection.range.rows
        let isWhole = isColumns ? selection.range.isWholeColumns : selection.range.isWholeRows
        if self.geometry == geometry, self.chosen == chosen, self.isWhole == isWhole { return }
        (self.geometry, self.chosen, self.isWhole) = (geometry, chosen, isWhole)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let geometry, let context = UIGraphicsGetCurrentContext() else { return }
        // The part that scrolls first. What stays in its place covers it.
        let panes: [SheetGeometry.Pane] = isColumns ? [.body, .left] : [.body, .top]
        for pane in panes {
            guard let cells = geometry.cells(in: pane) else { continue }
            let frame = geometry.frame(of: pane)
            let part = isColumns
                ? CGRect(x: frame.minX, y: 0, width: frame.width, height: bounds.height)
                : CGRect(x: 0, y: frame.minY, width: bounds.width, height: frame.height)
            context.saveGState()
            context.clip(to: part)
            draw(isColumns ? cells.columns : cells.rows, geometry, pane, context)
            context.restoreGState()
        }
        Self.edge.setFill()
        let line = 1 / max(contentScaleFactor, 1)
        context.fill(
            isColumns
                ? CGRect(x: 0, y: bounds.height - line, width: bounds.width, height: line)
                : CGRect(x: bounds.width - line, y: 0, width: line, height: bounds.height)
        )
    }

    private func draw(
        _ indices: ClosedRange<Int>, _ geometry: SheetGeometry, _ pane: SheetGeometry.Pane, _ context: CGContext
    ) {
        let axis = isColumns ? geometry.columns : geometry.rows, frame = geometry.frame(of: pane)
        let start = geometry.start(of: pane), line = 1 / max(contentScaleFactor, 1)
        for index in indices where axis.size(of: index) > 0 {
            let from = axis.start(of: index) * geometry.zoom - (isColumns ? start.x - frame.minX : start.y - frame.minY)
            let length = axis.size(of: index) * geometry.zoom, isChosen = chosen?.contains(index) == true
            let box = isColumns
                ? CGRect(x: from, y: 0, width: length, height: bounds.height)
                : CGRect(x: 0, y: from, width: bounds.width, height: length)
            if isChosen {
                Self.mark.withAlphaComponent(isWhole ? 1 : 0.18).setFill()
                context.fill(box)
            }
            Self.edge.setFill()
            context.fill(
                isColumns
                    ? CGRect(x: box.maxX - line, y: 0, width: line, height: box.height)
                    : CGRect(x: 0, y: box.maxY - line, width: box.width, height: line)
            )
            draw(name(index), in: box, isChosen)
        }
    }

    private func name(_ index: Int) -> String {
        isColumns ? CellPosition.columnName(index) : String(index + 1)
    }

    private func draw(_ name: String, in box: CGRect, _ isChosen: Bool) {
        let color: UIColor = if !isChosen { .secondaryLabel } else { isWhole ? .systemBackground : Self.mark }
        let font = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: isChosen ? .semibold : .regular)
        let text = NSAttributedString(string: name, attributes: [.font: font, .foregroundColor: color])
        let size = text.size()
        // Between the names of very small rows there would be no room.
        guard size.height <= box.height + 3, size.width <= box.width + 1 else { return }
        text.draw(at: CGPoint(x: box.midX - size.width / 2, y: box.midY - size.height / 2))
    }
}
