import Foundation
import FormulaCore
import SheetCore

/// Where everything of a sheet is on the screen. The scroll position and the size of the screen are in points of the
/// screen, and everything of the sheet is larger or smaller by the zoom.
struct SheetGeometry: Equatable, Sendable {
    /// Rows and columns that stay in their place divide the screen into up to four parts.
    enum Pane: Int, CaseIterable, Sendable { case body, top, left, corner }

    enum Place: Equatable, Sendable {
        case cell(CellPosition)
        case column(Int), row(Int)
        /// Between the names of the columns and the numbers of the rows.
        case all
        /// The line after a row or column, to change its size.
        case columnEdge(Int), rowEdge(Int)
    }

    /// A small part of the sheet that is drawn at once.
    struct Tile: Hashable, Sendable {
        static let size = 256.0
        let pane: Pane
        let column, row: Int

        /// On the sheet, with the zoom.
        var frame: CGRect {
            CGRect(x: Double(column) * Self.size, y: Double(row) * Self.size, width: Self.size, height: Self.size)
        }
    }

    static let headerHeight = 26.0
    static let smallestZoom = 0.5, largestZoom = 3.0
    /// How far beside a line a finger may be.
    private static let reach = 9.0
    /// What has to be left to scroll in.
    private static let leastRoom = 90.0

    var columns: SheetAxis
    var rows: SheetAxis
    var frozen: (rows: Int, columns: Int) = (0, 0)
    var zoom = 1.0
    var size = CGSize.zero
    var offset = CGPoint.zero

    static func == (left: SheetGeometry, right: SheetGeometry) -> Bool {
        left.columns == right.columns && left.rows == right.rows && left.frozen == right.frozen
            && left.zoom == right.zoom && left.size == right.size && left.offset == right.offset
    }

    init(columns: SheetAxis, rows: SheetAxis, frozen: (rows: Int, columns: Int) = (0, 0)) {
        self.columns = columns
        self.rows = rows
        self.frozen = frozen
    }

    // MARK: Parts of the screen

    /// Wide enough for the longest number that is on the screen.
    var headerWidth: Double {
        let last = rows.index(at: (offset.y + frozenSize.height + size.height) / zoom) + 1
        return max(34, 14 + 8 * Double(String(last).count))
    }

    /// Where the cells begin.
    var origin: CGPoint { CGPoint(x: headerWidth, y: Self.headerHeight) }

    /// Nothing stays in its place where the screen is too small for it.
    var frozenSize: CGSize {
        let width = columns.start(of: frozen.columns) * zoom, height = rows.start(of: frozen.rows) * zoom
        return CGSize(
            width: size.width - width < Self.leastRoom + 40 ? 0 : width,
            height: size.height - height < Self.leastRoom + Self.headerHeight ? 0 : height
        )
    }

    /// On the screen.
    func frame(of pane: Pane) -> CGRect {
        let origin = origin, fixed = frozenSize
        let isRight = pane == .body || pane == .top, isLower = pane == .body || pane == .left
        let x = origin.x + (isRight ? fixed.width : 0), y = origin.y + (isLower ? fixed.height : 0)
        return CGRect(
            x: x, y: y, width: isRight ? max(size.width - x, 0) : fixed.width,
            height: isLower ? max(size.height - y, 0) : fixed.height
        )
    }

    /// The point of the sheet in the upper left corner of a part, with the zoom.
    func start(of pane: Pane) -> CGPoint {
        let fixed = frozenSize
        return CGPoint(
            x: pane == .body || pane == .top ? fixed.width + offset.x : 0,
            y: pane == .body || pane == .left ? fixed.height + offset.y : 0
        )
    }

    /// The cells that can be seen, also only in part. Nil when the part has no room.
    func cells(in pane: Pane) -> CellRange? {
        let frame = frame(of: pane), start = start(of: pane)
        guard frame.width > 0, frame.height > 0 else { return nil }
        return CellRange(
            rows: rows.indices(from: start.y / zoom, to: (start.y + frame.height) / zoom),
            columns: columns.indices(from: start.x / zoom, to: (start.x + frame.width) / zoom)
        )
    }

    /// - Parameter margin: how many more around those that can be seen.
    func tiles(in pane: Pane, margin: Int = 0) -> [Tile] {
        let frame = frame(of: pane), start = start(of: pane), size = Tile.size
        guard frame.width > 0, frame.height > 0 else { return [] }
        func places(_ from: Double, _ length: Double, _ whole: Double) -> ClosedRange<Int> {
            let last = max(0, Int((whole * zoom / size).rounded(.up)) - 1)
            let first = min(max(0, Int(from / size) - margin), last)
            return first...min(max(first, Int(((from + length) / size).rounded(.up)) - 1 + margin), last)
        }
        let lines = places(start.y, frame.height, rows.length)
        let across = places(start.x, frame.width, columns.length)
        return lines.flatMap { row in across.map { Tile(pane: pane, column: $0, row: row) } }
    }

    // MARK: Finding

    private func pane(at point: CGPoint) -> Pane {
        let fixed = frozenSize, origin = origin
        let isLeft = point.x < origin.x + fixed.width, isUpper = point.y < origin.y + fixed.height
        return isLeft ? (isUpper ? .corner : .left) : (isUpper ? .top : .body)
    }

    /// The point of the sheet at a point of the screen, without the zoom.
    func position(at point: CGPoint) -> CGPoint {
        let pane = pane(at: point), frame = frame(of: pane), start = start(of: pane)
        return CGPoint(x: (point.x - frame.minX + start.x) / zoom, y: (point.y - frame.minY + start.y) / zoom)
    }

    func cell(at point: CGPoint) -> CellPosition {
        let position = position(at: point)
        return CellPosition(row: rows.index(at: position.y), column: columns.index(at: position.x))
    }

    func place(at point: CGPoint) -> Place {
        let origin = origin, cell = cell(at: point), position = position(at: point)
        switch (point.x < origin.x, point.y < origin.y) {
        case (true, true): return .all
        case (false, false): return .cell(cell)
        case (false, true):
            let edge = Self.edge(near: position.x, of: cell.column, columns, reach: Self.reach / zoom)
            return edge.map(Place.columnEdge) ?? .column(cell.column)
        case (true, false):
            let edge = Self.edge(near: position.y, of: cell.row, rows, reach: Self.reach / zoom)
            return edge.map(Place.rowEdge) ?? .row(cell.row)
        }
    }

    private static func edge(near position: Double, of index: Int, _ axis: SheetAxis, reach: Double) -> Int? {
        // Small rows and columns can still be touched in the middle.
        let reach = min(reach, axis.size(of: index) / 4)
        if axis.end(of: index) - position < reach { return index }
        guard position - axis.start(of: index) < reach else { return nil }
        return axis.firstShown(from: index - 1, step: -1)
    }

    /// On the sheet, with the zoom.
    func box(of range: CellRange) -> CGRect {
        let x = columns.start(of: range.columns.lowerBound), y = rows.start(of: range.rows.lowerBound)
        return CGRect(
            x: x * zoom, y: y * zoom, width: (columns.end(of: range.columns.upperBound) - x) * zoom,
            height: (rows.end(of: range.rows.upperBound) - y) * zoom
        )
    }

    func box(of box: SheetBox) -> CGRect {
        CGRect(x: box.x * zoom, y: box.y * zoom, width: box.width * zoom, height: box.height * zoom)
    }

    /// The part of an area of the sheet that a part of the screen shows, in points of the screen.
    func frame(of box: CGRect, in pane: Pane) -> CGRect? {
        let frame = frame(of: pane), start = start(of: pane)
        let moved = box.offsetBy(dx: frame.minX - start.x, dy: frame.minY - start.y)
        let shown = moved.intersection(frame)
        return shown.isNull || shown.isEmpty ? nil : shown
    }

    /// Where cells are on the screen. Nil when they cannot be seen.
    func frame(of range: CellRange) -> CGRect? {
        let frames = Pane.allCases.compactMap { frame(of: box(of: range), in: $0) }
        return frames.first.map { first in frames.dropFirst().reduce(first) { $0.union($1) } }
    }

    // MARK: Scrolling

    /// How far somebody can scroll. A whole sheet would make the scroll bar useless, so the end moves away while
    /// somebody comes closer to it, as in Excel.
    func content(for extent: (rows: Int, columns: Int), _ selection: CellRange) -> CGSize {
        let seen = cells(in: .body)
        func last(_ filled: Int, _ chosen: Int, _ seen: Int, step: Int, most: Int) -> Int {
            min(((max(filled, chosen, seen) + step) / step + 1) * step, most) - 1
        }
        let row = last(
            extent.rows, selection.isWholeColumns ? 0 : selection.rows.upperBound, seen?.rows.upperBound ?? 0,
            step: 50, most: rows.count
        )
        let column = last(
            extent.columns, selection.isWholeRows ? 0 : selection.columns.upperBound, seen?.columns.upperBound ?? 0,
            step: 13, most: columns.count
        )
        let origin = origin
        return CGSize(
            width: origin.x + max(columns.end(of: column) * zoom, size.width - origin.x),
            height: origin.y + max(rows.end(of: row) * zoom, size.height - origin.y)
        )
    }

    /// The nearest scroll position that shows a cell completely.
    func offset(toShow cell: CellPosition) -> CGPoint {
        let box = box(of: CellRange(cell)), room = frame(of: .body).size, fixed = frozenSize
        func moved(_ offset: Double, _ low: Double, _ high: Double, _ fixed: Double, _ room: Double) -> Double {
            // These cells are always there.
            if high <= fixed { return offset }
            let start = low - fixed, end = high - fixed
            if start < offset || end - start > room { return max(start, 0) }
            return end > offset + room ? end - room : offset
        }
        return CGPoint(
            x: moved(offset.x, box.minX, box.maxX, fixed.width, room.width),
            y: moved(offset.y, box.minY, box.maxY, fixed.height, room.height)
        )
    }
}
