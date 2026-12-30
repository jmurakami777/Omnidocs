import FormulaCore
import SheetCore
import UIKit

extension SheetGrid {
    /// What a finger is moving.
    enum Drag {
        /// The chosen cells grow and shrink on the side away from the anchor. Typing goes on in the active cell.
        case range(anchor: CellPosition, active: CellPosition)
        case fill
        case columns(from: Int), rows(from: Int)
        /// With the place where the finger has begun.
        case width(column: Int, from: CGPoint), height(row: Int, from: CGPoint)
        /// A chart or picture, where it is at the moment, and where it and the finger have begun.
        case object(Int, SheetBox, from: (box: SheetBox, point: CGPoint), isResizing: Bool)
    }

    /// As far as a finger can miss a small handle.
    private static let reach = 24.0
    private static let doubleTap = Duration.milliseconds(350)
    private static let smallest = 6.0

    func addTouches() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        let second = UITapGestureRecognizer(target: self, action: #selector(tappedSecondary))
        second.buttonMaskRequired = .secondary
        second.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed))
        let pan = SheetPanRecognizer(target: self, action: #selector(dragged))
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        // Otherwise the sheet would scroll while a finger moves a handle.
        scroll.panGestureRecognizer.require(toFail: pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinched))
        for recognizer in [tap, second, press, pan, pinch] as [UIGestureRecognizer] {
            scroll.addGestureRecognizer(recognizer)
        }
        let menu = UIEditMenuInteraction(delegate: self)
        scroll.addInteraction(menu)
        self.menu = menu
    }

    // MARK: Tapping

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        guard let content else { return }
        let point = recognizer.location(in: self), sheet = content.shown.sheet
        isFilling = false
        if content.edit == nil, let object = object(at: point) {
            if content.object == object.id { return showMenu(at: point) }
            model.object = object.id
            return
        }
        switch geometry.place(at: point) {
        case .all:
            choose(CellRange(rows: 0...CellPosition.rows - 1, columns: 0...CellPosition.columns - 1), at: point)
        case .column(let column), .columnEdge(let column):
            choose(CellRange(rows: 0...CellPosition.rows - 1, columns: column...column), at: point)
        case .row(let row), .rowEdge(let row):
            choose(CellRange(rows: row...row, columns: 0...CellPosition.columns - 1), at: point)
        case .cell(let cell):
            if recognizer.modifierFlags.contains(.shift), content.edit == nil {
                model.choose(content.selection.extended(to: cell, in: sheet))
            } else {
                tap(SheetSelection(cell, in: sheet).active, at: point)
            }
        }
    }

    /// A whole column or row. A touch on one that is chosen already shows what can be done with it.
    private func choose(_ range: CellRange, at point: CGPoint) {
        guard let content else { return }
        let chosen = content.selection.range
        if content.edit == nil, chosen.isWholeColumns == range.isWholeColumns, chosen.contains(range) {
            return showMenu(at: point)
        }
        let first = geometry.cells(in: .body)?.start ?? range.start
        // Without this, typing would go into a cell far away.
        let active = CellPosition(
            row: range.isWholeColumns ? first.row : range.rows.lowerBound,
            column: range.isWholeRows ? first.column : range.columns.lowerBound
        )
        if model.choose(SheetSelection(range, active: active, in: content.shown.sheet)) { finishTyping() }
    }

    private func tap(_ cell: CellPosition, at point: CGPoint) {
        guard let content else { return }
        let time = ContinuousClock.now
        let isSecond = lastTap.map { $0.cell == cell && $0.time.duration(to: time) < Self.doubleTap } ?? false
        lastTap = (cell, time)
        if content.edit == nil {
            if let filter = model.filter(at: cell), isOnFilterButton(point, of: cell) {
                model.choose(cell)
                return present(.filter(filter, column: cell.column))
            }
            if isSecond {
                menu?.dismissMenu()
                model.beginEditing()
                return keyboard.open()
            }
            if content.selection.active == cell, content.object == nil { return showMenu(at: point) }
        }
        if model.choose(SheetSelection(cell, in: content.shown.sheet)) { finishTyping() }
    }

    /// The keyboard is only there while something is typed.
    private func finishTyping() {
        if model.edit == nil { keyboard.close() }
        keyboard.takeFocus()
    }

    private func isOnFilterButton(_ point: CGPoint, of cell: CellPosition) -> Bool {
        guard let frame = geometry.frame(of: CellRange(cell)) else { return false }
        let size = max(SheetPainter.filterButtonSize * geometry.zoom, 22)
        return point.x > frame.maxX - size - 4 && point.y > frame.maxY - size - 4
    }

    @objc private func tappedSecondary(_ recognizer: UITapGestureRecognizer) {
        chooseForMenu(recognizer.location(in: self))
    }

    @objc private func pressed(_ recognizer: UILongPressGestureRecognizer) {
        if recognizer.state == .began { chooseForMenu(recognizer.location(in: self)) }
    }

    /// Leaves the chosen cells alone when the finger is on one of them.
    private func chooseForMenu(_ point: CGPoint) {
        guard let content, content.edit == nil else { return }
        if let object = object(at: point) {
            model.object = object.id
            return showMenu(at: point)
        }
        let sheet = content.shown.sheet, chosen = content.selection.range
        let all = (rows: 0...CellPosition.rows - 1, columns: 0...CellPosition.columns - 1)
        let range: CellRange = switch geometry.place(at: point) {
        case .all: CellRange(rows: all.rows, columns: all.columns)
        case .column(let column), .columnEdge(let column): CellRange(rows: all.rows, columns: column...column)
        case .row(let row), .rowEdge(let row): CellRange(rows: row...row, columns: all.columns)
        case .cell(let cell): CellRange(cell)
        }
        if !chosen.contains(range) || range.isWholeColumns != chosen.isWholeColumns && !chosen.isWholeRows {
            model.choose(SheetSelection(range, in: sheet))
        }
        keyboard.takeFocus()
        showMenu(at: point)
    }

    // MARK: Dragging

    /// What a finger at this point would move. Nil: the sheet scrolls.
    private func startOfDrag(at point: CGPoint) -> Drag? {
        guard let content else { return nil }
        let shown = content.shown, place = geometry.place(at: point)
        if isFilling, isNear(point, handle: .end) { return .fill }
        if content.edit == nil, let id = content.object, let object = shown.objects.first(where: { $0.id == id }),
            let frame = frame(of: object, in: shown),
            frame.insetBy(dx: -Self.reach / 2, dy: -Self.reach / 2).contains(point) {
            let isResizing = abs(point.x - frame.maxX) < Self.reach && abs(point.y - frame.maxY) < Self.reach
            let box = box(of: object, in: shown)
            return .object(id, box, from: (box, travelled(point)), isResizing: isResizing)
        }
        switch place {
        case .columnEdge(let column): return content.edit == nil ? .width(column: column, from: point) : nil
        case .rowEdge(let row): return content.edit == nil ? .height(row: row, from: point) : nil
        case .column(let column):
            let isChosen = content.selection.range.isWholeColumns && content.selection.range.columns.contains(column)
            return isMouse || isChosen ? .columns(from: column) : nil
        case .row(let row):
            let isChosen = content.selection.range.isWholeRows && content.selection.range.rows.contains(row)
            return isMouse || isChosen ? .rows(from: row) : nil
        case .all: return nil
        case .cell(let cell):
            if let range = handledRange, !isFilling {
                if isNear(point, handle: .end) { return .range(anchor: range.start, active: content.selection.active) }
                if isNear(point, handle: .start) { return .range(anchor: range.end, active: content.selection.active) }
            }
            return isMouse ? .range(anchor: cell, active: cell) : nil
        }
    }

    /// How far a finger has come, together with the sheet that has scrolled below it. Positions on the sheet would
    /// jump where the rows and columns end that stay in their place.
    private func travelled(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + geometry.offset.x, y: point.y + geometry.offset.y)
    }

    private enum Handle { case start, end }

    private func isNear(_ point: CGPoint, handle: Handle) -> Bool {
        guard let range = handledRange, let frame = geometry.frame(of: range) else { return false }
        let corner = handle == .end ? CGPoint(x: frame.maxX, y: frame.maxY) : frame.origin
        return hypot(point.x - corner.x, point.y - corner.y) < Self.reach
    }

    @objc private func dragged(_ recognizer: UIPanGestureRecognizer) {
        let point = recognizer.location(in: self)
        switch recognizer.state {
        case .began:
            drag = startOfDrag(at: touchStart)
            menu?.dismissMenu()
            keyboard.takeFocus()
            startScroller()
            move(to: point)
        case .changed: move(to: point)
        case .ended: finishDrag(at: point)
        default:
            drag = nil
            finishDrag(at: point)
        }
    }

    private func move(to point: CGPoint) {
        guard let content, let drag else { return }
        let sheet = content.shown.sheet
        let cell = geometry.cell(at: inside(point))
        let allRows = 0...CellPosition.rows - 1, allColumns = 0...CellPosition.columns - 1
        switch drag {
        case .range(let anchor, let active):
            let range = CellRange(anchor, cell)
            model.choose(SheetSelection(range, active: range.contains(active) ? active : anchor, in: sheet))
        case .fill:
            target = Self.target(of: content.selection.range, to: cell)
            layoutCells()
        case .columns(let first):
            let range = CellRange(rows: allRows, columns: min(first, cell.column)...max(first, cell.column))
            model.choose(SheetSelection(range, active: CellPosition(row: 0, column: first), in: sheet))
        case .rows(let first):
            let range = CellRange(rows: min(first, cell.row)...max(first, cell.row), columns: allColumns)
            model.choose(SheetSelection(range, active: CellPosition(row: first, column: 0), in: sheet))
        case .width: showSizeLine(CGRect(x: point.x - 0.75, y: 0, width: 1.5, height: bounds.height))
        case .height: showSizeLine(CGRect(x: 0, y: point.y - 0.75, width: bounds.width, height: 1.5))
        case .object(let id, _, let start, let isResizing):
            let now = travelled(point), zoom = geometry.zoom
            let (x, y) = (Double(now.x - start.point.x) / zoom, Double(now.y - start.point.y) / zoom)
            var box = start.box
            if isResizing {
                (box.width, box.height) = (max(box.width + x, 40), max(box.height + y, 30))
            } else {
                (box.x, box.y) = (max(box.x + x, 0), max(box.y + y, 0))
            }
            self.drag = .object(id, box, from: start, isResizing: isResizing)
            layoutCells()
        }
    }

    /// Names at the edge belong to the cells beside them.
    private func inside(_ point: CGPoint) -> CGPoint {
        let origin = geometry.origin
        return CGPoint(
            x: min(max(point.x, origin.x), bounds.width - 1), y: min(max(point.y, origin.y), bounds.height - 1)
        )
    }

    /// Cells go on in one direction, the one in which the finger is farther away.
    static func target(of source: CellRange, to cell: CellPosition) -> CellRange? {
        let rows = source.rows, columns = source.columns
        let down = max(cell.row - rows.upperBound, rows.lowerBound - cell.row, 0)
        let across = max(cell.column - columns.upperBound, columns.lowerBound - cell.column, 0)
        guard down > 0 || across > 0 else { return nil }
        var target = source
        if down >= across {
            target.rows = min(rows.lowerBound, cell.row)...max(rows.upperBound, cell.row)
        } else {
            target.columns = min(columns.lowerBound, cell.column)...max(columns.upperBound, cell.column)
        }
        return target
    }

    private func finishDrag(at point: CGPoint) {
        let done = drag, target = target
        stopScroller()
        showSizeLine(nil)
        (drag, self.target) = (nil, nil)
        switch done {
        case .fill:
            isFilling = false
            if let target { Task { await model.fill(to: target) } }
        case .width(let column, let start):
            resize(.columns, column, to: geometry.columns.size(of: column) + Double(point.x - start.x) / geometry.zoom)
        case .height(let row, let start):
            resize(.rows, row, to: geometry.rows.size(of: row) + Double(point.y - start.y) / geometry.zoom)
        case .object(let id, let box, _, _):
            // Until the workbook knows the new place, the picture stays where the finger has left it.
            drag = done
            Task {
                await model.moveObject(id, to: box)
                drag = nil
                layoutCells()
            }
        case .range where !isMouse && model.edit == nil: showMenu(at: point)
        case .range, .columns, .rows, nil: break
        }
        layoutCells()
    }

    private func resize(_ axis: ReferenceChange.Axis, _ index: Int, to size: Double) {
        Task { await model.resize(axis, index, to: max(size, Self.smallest)) }
    }

    // MARK: Scrolling while dragging

    private func startScroller() {
        stopScroller()
        let link = CADisplayLink(target: self, selector: #selector(scrollOn))
        link.add(to: .main, forMode: .common)
        scroller = link
    }

    private func stopScroller() {
        scroller?.invalidate()
        scroller = nil
    }

    /// Goes on in the direction of a finger that is at the edge.
    @objc private func scrollOn() {
        guard let pan = scroll.gestureRecognizers?.first(where: { $0 is SheetPanRecognizer }) else { return }
        switch drag {
        case .width, .height, nil: return
        default: break
        }
        let point = pan.location(in: self), body = geometry.frame(of: .body), edge = 32.0
        func step(_ place: Double, _ low: Double, _ high: Double) -> Double {
            if place > high - edge { return min(place - high + edge, edge) / 3 }
            return place < low + edge && place > low - edge ? -min(low + edge - place, edge) / 3 : 0
        }
        let x = step(point.x, body.minX, body.maxX), y = step(point.y, body.minY, body.maxY)
        // At the edge of what stays in its place, only somebody who comes from the other side wants to go on.
        let offset = CGPoint(x: max(geometry.offset.x + x, 0), y: max(geometry.offset.y + y, 0))
        guard offset != geometry.offset else { return }
        moveTo(offset)
        move(to: point)
    }

    // MARK: Zoom

    @objc private func pinched(_ recognizer: UIPinchGestureRecognizer) {
        guard content != nil else { return }
        switch recognizer.state {
        case .began: isZooming = true
        case .changed:
            let point = recognizer.location(in: self), old = geometry.position(at: point)
            let zoom = geometry.zoom * recognizer.scale
            recognizer.scale = 1
            geometry.zoom = min(max(zoom, SheetGeometry.smallestZoom), SheetGeometry.largestZoom)
            let origin = geometry.origin
            // The same cell stays between the fingers.
            moveTo(CGPoint(
                x: old.x * geometry.zoom - point.x + origin.x, y: old.y * geometry.zoom - point.y + origin.y
            ))
        default:
            isZooming = false
            // Pictures of the same size can be used again.
            geometry.zoom = (geometry.zoom * 20).rounded() / 20
            model.zoom = geometry.zoom
            layoutCells()
        }
    }
}

extension SheetGrid: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        touchStart = touch.location(in: self)
        isMouse = touch.type == .indirectPointer
        return true
    }

    /// Nil: this is not about dragging.
    func shouldDrag(_ recognizer: UIGestureRecognizer) -> Bool? {
        recognizer is SheetPanRecognizer ? startOfDrag(at: touchStart) != nil : nil
    }
}

/// So that the grid finds its own recognizer among those of the scroll view.
private final class SheetPanRecognizer: UIPanGestureRecognizer {}
