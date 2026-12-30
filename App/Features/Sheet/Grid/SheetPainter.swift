import FormulaCore
import SheetCore
import UIKit

/// Draws a part of a sheet. It does not need the main actor, because everything comes from a copy.
struct SheetPainter {
    /// What a tile needs.
    struct Order: Sendable {
        let shown: ShownSheet
        let tile: SheetGeometry.Tile
        let zoom, scale: Double
    }

    private static let gridColor = UIColor(rgb: 0xD9DCD8)
    static let filterButtonSize = 18.0

    private let shown: ShownSheet
    private let zoom: Double
    /// The part of the sheet to draw, with the zoom.
    private let area: CGRect
    /// The thinnest line that the screen or the paper has.
    private let hairline: Double
    private let context: CGContext
    /// On paper there is nothing to touch, and lines between the cells only when their author wants them.
    private var isForPaper = false
    private var hidesGrid = false

    nonisolated static func image(_ order: Order) async -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = order.scale
        format.opaque = true
        format.preferredRange = .standard
        let area = order.tile.frame
        return UIGraphicsImageRenderer(size: area.size, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin: .zero, size: area.size))
            SheetPainter(
                shown: order.shown, zoom: order.zoom, area: area, hairline: 1 / order.scale,
                in: renderer.cgContext
            ).draw()
        }
    }

    func draw() {
        let columns = shown.columns.indices(from: area.minX / zoom, to: area.maxX / zoom)
        let rows = shown.rows.indices(from: area.minY / zoom, to: area.maxY / zoom)
        if !hidesGrid { drawGrid(columns, rows) }
        let plan = SheetCellPlan(CellRange(rows: rows, columns: columns), of: shown, width: SheetText.measure.width)
        UIColor.white.setFill()
        for box in plan.mergedBoxes { context.fill(inner(box)) }
        for fill in plan.fills {
            UIColor(rgb: fill.color).setFill()
            context.fill(frame(fill.box))
        }
        for line in plan.lines { draw(line) }
        for piece in plan.pieces { draw(piece) }
        if !isForPaper { drawSigns(CellRange(rows: rows, columns: columns)) }
    }

    /// Sheets can be so large that only the distance to this part is exact enough for drawing.
    private func frame(_ box: SheetBox) -> CGRect {
        CGRect(
            x: box.x * zoom - area.minX, y: box.y * zoom - area.minY, width: box.width * zoom, height: box.height * zoom
        )
    }

    /// Leaves the lines around a cell as they are.
    private func inner(_ box: SheetBox) -> CGRect {
        let frame = frame(box)
        return CGRect(
            x: frame.minX, y: frame.minY, width: max(frame.width - hairline, 0), height: max(frame.height - hairline, 0)
        )
    }

    // MARK: Lines

    private func drawGrid(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) {
        Self.gridColor.setFill()
        for column in columns where shown.columns.size(of: column) > 0 {
            let x = snapped(shown.columns.end(of: column) * zoom - area.minX) - hairline
            context.fill(CGRect(x: x, y: 0, width: hairline, height: area.height))
        }
        for row in rows where shown.rows.size(of: row) > 0 {
            let y = snapped(shown.rows.end(of: row) * zoom - area.minY) - hairline
            context.fill(CGRect(x: 0, y: y, width: area.width, height: hairline))
        }
    }

    private func snapped(_ position: Double) -> Double { (position / hairline).rounded() * hairline }

    private func draw(_ line: SheetCellPlan.Line) {
        let style = line.line.style, width = max(style.width * 0.75 * zoom, hairline)
        let x = snapped(line.x * zoom - area.minX) - hairline / 2, y = snapped(line.y * zoom - area.minY) - hairline / 2
        let length = line.length * zoom
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(UIColor(rgb: line.color).cgColor)
        if style == .double {
            let one = max(width / 3, hairline)
            context.setLineWidth(one)
            for side in [-one, one] { stroke(x, y, length, line.isVertical, beside: side) }
            return
        }
        context.setLineWidth(width)
        let dashes = Self.dashes(style)
        if !dashes.isEmpty { context.setLineDash(phase: 0, lengths: dashes.map { $0 * max(width, 0.75 * zoom) }) }
        stroke(x, y, length, line.isVertical, beside: 0)
    }

    private func stroke(_ x: Double, _ y: Double, _ length: Double, _ isVertical: Bool, beside: Double) {
        let start = CGPoint(x: isVertical ? x + beside : x, y: isVertical ? y : y + beside)
        context.move(to: start)
        context.addLine(to: CGPoint(x: isVertical ? start.x : x + length, y: isVertical ? y + length : start.y))
        context.strokePath()
    }

    private static func dashes(_ style: CellLook.Line.Style) -> [CGFloat] {
        switch style {
        case .hair, .dotted: [1, 1]
        case .dashed, .mediumDashed: [4, 2]
        case .dashDot, .mediumDashDot, .slantDashDot: [4, 2, 1, 2]
        case .dashDotDot, .mediumDashDotDot: [4, 2, 1, 2, 1, 2]
        case .thin, .medium, .thick, .double: []
        }
    }

    // MARK: Texts

    private func draw(_ piece: SheetCellPlan.Piece) {
        let look = piece.look, isTurned = look.rotation != 0 && look.rotation != 255
        let side: NSTextAlignment = switch piece.side {
        case .left: .left
        case .center: .center
        case .right: .right
        }
        let attributes = SheetText.attributes(look, zoom: zoom, color: piece.color, side: side)
        let text = NSAttributedString(string: SheetText.shown(piece.text, look), attributes: attributes)
        context.saveGState()
        defer { context.restoreGState() }
        context.clip(to: frame(isTurned ? piece.box : piece.room))
        if isTurned { return drawTurned(text, piece) }
        let indent = Double(look.indent) * SheetCellPlan.indent * zoom, margin = SheetCellPlan.margin * zoom
        var room = frame(piece.room).insetBy(dx: margin, dy: 0)
        if piece.side == .right { room.size.width -= indent } else if piece.side == .left {
            room.origin.x += indent
            room.size.width -= indent
        }
        guard look.wraps else { return drawLine(text, in: room, piece) }
        let height = text.boundingRect(
            with: CGSize(width: max(room.width, 1), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil
        ).height
        room.origin.y = top(height, in: room, look)
        room.size.height = max(height, room.height)
        text.draw(with: room, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
    }

    private func drawLine(_ text: NSAttributedString, in room: CGRect, _ piece: SheetCellPlan.Piece) {
        let size = text.size(), own = frame(piece.box)
        let x = switch piece.side {
        case .left: room.minX
        case .right: room.maxX - size.width
        // In the middle of its own cell, also when it uses others.
        case .center: own.midX - size.width / 2
        }
        text.draw(at: CGPoint(x: x, y: top(size.height, in: room, piece.look)))
    }

    private func top(_ height: Double, in room: CGRect, _ look: CellLook) -> Double {
        switch look.vertical {
        // Of a text that is too high, the beginning is shown.
        case .top, .justify: room.minY + zoom
        case .center, .distributed: height > room.height ? room.minY : room.midY - height / 2
        case .bottom: height > room.height && look.wraps ? room.minY : room.maxY - height - zoom / 2
        }
    }

    private func drawTurned(_ text: NSAttributedString, _ piece: SheetCellPlan.Piece) {
        let size = text.size(), angle = -Double(piece.look.rotation) * .pi / 180, box = frame(piece.box)
        let across: CGFloat = abs(cos(CGFloat(angle))), down: CGFloat = abs(sin(CGFloat(angle)))
        let width = size.width * across + size.height * down, height = size.width * down + size.height * across
        let x = switch piece.side {
        case .left where piece.look.horizontal != .general: box.minX + width / 2 + zoom
        case .right: box.maxX - width / 2 - zoom
        default: box.midX
        }
        context.translateBy(x: x, y: top(height, in: box, piece.look) + height / 2)
        context.rotate(by: angle)
        text.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
    }

    // MARK: Signs

    /// The buttons of filters, and the corners of cells that have something to tell.
    private func drawSigns(_ range: CellRange) {
        for filter in shown.filters where range.rows.contains(filter.range.rows.lowerBound) {
            for column in filter.range.columns where range.columns.contains(column) {
                let cell = CellPosition(row: filter.range.rows.lowerBound, column: column)
                if shown.columns.size(of: column) > 0, shown.rows.size(of: cell.row) > 0 {
                    drawFilterButton(frame(shown.box(of: cell)), isActive: filter.conditions[column] != nil)
                }
            }
        }
        for cell in shown.sheet.comments.keys where range.contains(cell) {
            drawCorner(frame(shown.box(of: cell)), isRight: true, UIColor(rgb: 0xC0392B))
        }
        for address in shown.state.stale where address.sheet == shown.sheet.id && range.contains(address.cell) {
            drawCorner(frame(shown.box(of: address.cell)), isRight: false, UIColor(rgb: 0xB7791F))
        }
        for address in shown.state.circular where address.sheet == shown.sheet.id && range.contains(address.cell) {
            drawCorner(frame(shown.box(of: address.cell)), isRight: false, UIColor(rgb: 0x7030A0))
        }
    }

    private func drawCorner(_ cell: CGRect, isRight: Bool, _ color: UIColor) {
        let size = min(6 * zoom, cell.width / 2, cell.height / 2), x = isRight ? cell.maxX - hairline : cell.minX
        context.setFillColor(color.cgColor)
        context.move(to: CGPoint(x: x, y: cell.minY))
        context.addLine(to: CGPoint(x: isRight ? x - size : x + size, y: cell.minY))
        context.addLine(to: CGPoint(x: x, y: cell.minY + size))
        context.fillPath()
    }

    private func drawFilterButton(_ cell: CGRect, isActive: Bool) {
        let size = min(Self.filterButtonSize, cell.height / zoom, cell.width / zoom) * zoom - 2 * zoom
        guard size > 4 else { return }
        let button = CGRect(x: cell.maxX - size - zoom, y: cell.maxY - size - zoom, width: size, height: size)
        context.setFillColor(UIColor(rgb: isActive ? 0x1C7A3B : 0xF2F3EE).cgColor)
        context.addPath(CGPath(roundedRect: button, cornerWidth: size / 5, cornerHeight: size / 5, transform: nil))
        context.fillPath()
        context.setStrokeColor(UIColor(rgb: isActive ? 0xFFFFFF : 0x404744).cgColor)
        context.setLineWidth(max(size / 10, hairline))
        // Three lines that become shorter.
        for (index, part) in [0.3, 0.2, 0.09].enumerated() {
            let y = button.minY + size * (0.3 + 0.2 * Double(index))
            context.move(to: CGPoint(x: button.midX - size * part, y: y))
            context.addLine(to: CGPoint(x: button.midX + size * part, y: y))
        }
        context.strokePath()
    }
}

extension SheetPainter {
    init(shown: ShownSheet, zoom: Double, area: CGRect, hairline: Double, in context: CGContext) {
        self.init(
            shown: shown, zoom: zoom, area: area, hairline: hairline, context: context,
            hidesGrid: shown.sheet.hidesGridLines
        )
    }

    init(onPaper shown: ShownSheet, scale: Double, area: CGRect, showsGrid: Bool, in context: CGContext) {
        self.init(
            shown: shown, zoom: scale, area: area, hairline: 0.4, context: context, isForPaper: true,
            hidesGrid: !showsGrid
        )
    }
}

extension ShownSheet {
    /// Of a cell, or of all cells that are merged with it.
    func box(of cell: CellPosition) -> SheetBox {
        let range = merges.first { $0.contains(cell) } ?? CellRange(cell)
        let x = columns.start(of: range.columns.lowerBound), y = rows.start(of: range.rows.lowerBound)
        return SheetBox(
            x: x, y: y, width: columns.end(of: range.columns.upperBound) - x,
            height: rows.end(of: range.rows.upperBound) - y
        )
    }
}
