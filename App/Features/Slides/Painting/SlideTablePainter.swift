import SlideCore
import UIKit

struct SlideTablePainter {
    let table: SlideTable
    let painter: SlidePainter

    /// Long texts make rows higher than the file says.
    static func heights(of table: SlideTable) -> [Double] {
        var heights = table.rows
        for (row, cells) in table.cells.enumerated() where heights.indices.contains(row) {
            for (column, cell) in cells.enumerated() where !cell.isCovered && cell.rows == 1 {
                guard !cell.text.paragraphs.isEmpty, cell.text.direction == .normal else { continue }
                let size = CGSize(width: width(of: cell, column, table), height: heights[row])
                heights[row] = max(heights[row], SlideTextPlace.height(cell.text, size: size))
            }
        }
        return heights
    }

    private static func width(of cell: SlideTable.Cell, _ column: Int, _ table: SlideTable) -> Double {
        table.columns.dropFirst(column).prefix(max(cell.columns, 1)).reduce(0, +)
    }

    /// From the upper left corner of the table.
    static func area(row: Int, column: Int, of table: SlideTable, heights: [Double]) -> CGRect {
        let cell = table.cells[row][column]
        return CGRect(
            x: table.columns.prefix(column).reduce(0, +), y: heights.prefix(row).reduce(0, +),
            width: width(of: cell, column, table), height: heights.dropFirst(row).prefix(max(cell.rows, 1)).reduce(0, +)
        )
    }

    func paint(in context: CGContext, hiddenText: Deck.TextPlace?) {
        let heights = Self.heights(of: table)
        var cells: [(cell: SlideTable.Cell, area: CGRect)] = []
        for (row, all) in table.cells.enumerated() where heights.indices.contains(row) {
            for (column, cell) in all.enumerated() where !cell.isCovered {
                let area = Self.area(row: row, column: column, of: table, heights: heights)
                cells.append((cell, area))
                context.saveGState()
                context.clip(to: area)
                painter.paint(cell.fill, area: area, in: context)
                if hiddenText != hiddenText.map({ .cell($0.item, row: row, column: column) }) || hiddenText == nil {
                    painter.paint(cell.text, area: area, in: context)
                }
                context.restoreGState()
            }
        }
        // Lines lie above the colors of the neighbours.
        for (cell, area) in cells {
            let (left, right) = (CGPoint(x: area.minX, y: area.minY), CGPoint(x: area.maxX, y: area.minY))
            let (low, end) = (CGPoint(x: area.minX, y: area.maxY), CGPoint(x: area.maxX, y: area.maxY))
            stroke(cell.left, left, low, in: context)
            stroke(cell.right, right, end, in: context)
            stroke(cell.top, left, right, in: context)
            stroke(cell.bottom, low, end, in: context)
        }
    }

    private func stroke(_ line: SlideLine?, _ start: CGPoint, _ end: CGPoint, in context: CGContext) {
        guard let line, line.width > 0 else { return }
        context.setStrokeColor(UIColor(line.color).cgColor)
        context.setLineWidth(line.width)
        context.setLineCap(.square)
        context.strokeLineSegments(between: [start, end])
        context.setLineCap(.butt)
    }
}
