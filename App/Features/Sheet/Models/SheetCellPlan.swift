import FormulaCore
import SheetCore

/// What stands where in a part of a sheet, before anything is drawn. All sizes are without the zoom.
struct SheetCellPlan {
    enum Side: Sendable { case left, center, right }

    struct Piece: Equatable, Sendable {
        let cell: CellPosition
        /// The cell itself, or all cells that are merged.
        let box: SheetBox
        /// Long texts also use the empty cells beside them.
        let room: SheetBox
        let text: String
        let look: CellLook
        /// Of the letters. Nil: black.
        let color: UInt32?
        let side: Side
    }

    struct Fill: Equatable, Sendable {
        let box: SheetBox
        let color: UInt32
    }

    struct Line: Equatable, Sendable {
        /// The upper or left end.
        let x, y, length: Double
        let isVertical: Bool
        let line: CellLook.Line
        let color: UInt32
    }

    /// The width of a text in one line, without the zoom.
    typealias Width = (String, CellLook) -> Double

    /// How far beside the part a long text can begin.
    private static let farthest = 40
    static let margin = Workbook.cellMargin
    /// One step of "indent".
    static let indent = 9.0
    private static let colors: [String: UInt32] = [
        "black": 0x000000, "blue": 0x0000FF, "cyan": 0x00FFFF, "green": 0x00FF00, "magenta": 0xFF00FF, "red": 0xFF0000,
        "white": 0xFFFFFF, "yellow": 0xFFFF00,
    ]

    private(set) var pieces: [Piece] = []
    private(set) var fills: [Fill] = []
    private(set) var lines: [Line] = []
    /// Merged cells hide the lines of the grid under them.
    private(set) var mergedBoxes: [SheetBox] = []

    private let book: Workbook
    private let sheet: Sheet
    private let columns, rows: SheetAxis
    private let runs: [Sheet.ColumnRun]
    /// Those in the same rows, and those that this part shows.
    private let nearMerges, merges: [CellRange]
    private let width: Width

    init(_ range: CellRange, of shown: ShownSheet, width: @escaping Width) {
        book = shown.book
        sheet = shown.sheet
        columns = shown.columns
        rows = shown.rows
        runs = shown.columnRuns
        self.width = width
        nearMerges = shown.merges.filter { $0.rows.overlaps(range.rows) }
        merges = nearMerges.filter { $0.overlap(range) != nil }
        addColumns(range)
        sheet.grid.forEachRow(in: range.rows) { number, row in
            if rows.size(of: number) > 0 { add(row, number, range) }
        }
        for merged in merges { add(merged) }
    }

    private func box(_ range: CellRange) -> SheetBox {
        let x = columns.start(of: range.columns.lowerBound), y = rows.start(of: range.rows.lowerBound)
        return SheetBox(
            x: x, y: y, width: columns.end(of: range.columns.upperBound) - x,
            height: rows.end(of: range.rows.upperBound) - y
        )
    }

    private func isMerged(_ cell: CellPosition) -> Bool { nearMerges.contains { $0.contains(cell) } }

    // MARK: Colors and lines

    /// Whole columns can have a color, also where they have no cells.
    private mutating func addColumns(_ range: CellRange) {
        for run in runs where run.look != 0 && !run.isHidden {
            let look = book.styles[look: run.look], both = run.columns.clamped(to: range.columns)
            guard run.columns.overlaps(range.columns), look.fill != nil || !look.lines.isEmpty else { continue }
            for number in range.rows where rows.size(of: number) > 0 {
                let row = sheet.grid[row: number]
                // A look of the whole row wins.
                if let row, sheet.look(of: row) != nil { continue }
                for column in both where row?[column] == nil {
                    decorate(CellRange(CellPosition(row: number, column: column)), look)
                }
            }
        }
    }

    private mutating func decorate(_ range: CellRange, _ look: CellLook) {
        let box = box(range)
        guard box.width > 0, box.height > 0 else { return }
        if let color = look.fill.flatMap(book.styles.palette.rgb) { fills.append(Fill(box: box, color: color)) }
        for (edge, line) in look.lines {
            let color = line.color.flatMap(book.styles.palette.rgb) ?? 0
            let isVertical = edge == .left || edge == .right
            lines.append(Line(
                x: edge == .right ? box.x + box.width : box.x, y: edge == .bottom ? box.y + box.height : box.y,
                length: isVertical ? box.height : box.width, isVertical: isVertical, line: line, color: color
            ))
        }
    }

    // MARK: Texts

    private mutating func add(_ row: Row, _ number: Int, _ range: CellRange) {
        if let own = sheet.look(of: row) {
            for column in range.columns where row[column] == nil && columns.size(of: column) > 0 {
                let cell = CellPosition(row: number, column: column)
                if !isMerged(cell) { decorate(CellRange(cell), book.styles[look: own]) }
            }
        }
        let first = range.columns.lowerBound - Self.farthest, last = range.columns.upperBound + Self.farthest
        for cell in row.cells where cell.column >= first && cell.column <= last {
            let position = CellPosition(row: number, column: cell.column)
            let isInside = range.columns.contains(cell.column)
            guard columns.size(of: cell.column) > 0, !isMerged(position) else { continue }
            let look = book.styles[look: cell.look]
            if isInside { decorate(CellRange(position), look) }
            if cell.value.isEmpty { continue }
            // Only texts reach into other cells.
            guard isInside || cell.value.isText && !look.wraps else { continue }
            let own = box(CellRange(position))
            guard let piece = piece(cell, position, own, look, beside: row) else { continue }
            let start = columns.start(of: range.columns.lowerBound), end = columns.end(of: range.columns.upperBound)
            if piece.room.x < end, piece.room.x + piece.room.width > start { pieces.append(piece) }
        }
    }

    private mutating func add(_ merged: CellRange) {
        let look = book.styles[look: sheet.look(at: merged.start)], box = box(merged)
        guard box.width > 0, box.height > 0 else { return }
        mergedBoxes.append(box)
        var frame = look
        // The lines on the other side belong to the last cell.
        let end = book.styles[look: sheet.look(at: merged.end)]
        for edge in [CellLook.Edge.right, .bottom] where frame.lines[edge] == nil {
            frame.lines[edge] = end.lines[edge]
        }
        decorate(merged, frame)
        guard let cell = sheet.grid[merged.start], !cell.value.isEmpty else { return }
        if let piece = piece(cell, merged.start, box, look, beside: nil) { pieces.append(piece) }
    }

    /// - Parameter beside: the row of the cell. Nil: the text has to stay in its own cell.
    private func piece(
        _ cell: Cell, _ position: CellPosition, _ box: SheetBox, _ look: CellLook, beside: Row?
    ) -> Piece? {
        let side = Self.side(of: cell.value, look)
        let room = box.width - 2 * Self.margin - Double(look.indent) * Self.indent
        var color = look.textColor.flatMap(book.styles.palette.rgb), text: String, wide = box
        switch cell.value {
        case .number(let number):
            let shown = look.format.look(cell.value, date1904: book.date1904)
            if let name = shown?.color { color = Self.colors[name.lowercased()] ?? color }
            text = shown?.text ?? "########"
            if look.format.isGeneral { text = shortened(text, number, look, room) }
            // Half a number would be a wrong number.
            if width(text, look) > room + 0.5, look.rotation == 0 { text = signs(look, room) }
        case .text(let own):
            text = look.format.text(cell.value) ?? own
            if !look.wraps, look.rotation == 0, let beside, width(text, look) > room {
                wide = widened(box, side, by: width(text, look) - room, position, beside)
            }
        default: text = cell.value.text
        }
        guard !text.isEmpty else { return nil }
        return Piece(cell: position, box: box, room: wide, text: text, look: look, color: color, side: side)
    }

    private static func side(of value: CellValue, _ look: CellLook) -> Side {
        switch look.horizontal {
        case .left, .fill, .justify, .distributed: return .left
        case .right: return .right
        case .center, .centerContinuous: return .center
        case .general:
            switch value {
            case .number: return .right
            case .bool, .error: return .center
            case .text, .empty: return .left
            }
        }
    }

    /// Without a format, a number loses the digits behind the point for which there is no room.
    private func shortened(_ text: String, _ number: Double, _ look: CellLook, _ room: Double) -> String {
        guard width(text, look) > room else { return text }
        // "0.00001" would say much less than "1.2E-05".
        let isLarge = text.contains("E") || !text.contains(".") || abs(number) < 0.001
        for digits in stride(from: 9, through: 0, by: -1) {
            let zeros = digits > 0 ? "." + String(repeating: "#", count: digits) : ""
            let code = isLarge ? "0" + zeros.replacing("#", with: "0") + "E+00" : "0" + zeros
            guard var new = NumberFormat(code).text(.number(number)) else { continue }
            if new.last == "." { new.removeLast() }
            // Zero would be a wrong number.
            if number != 0, !isLarge, !new.contains(where: { ("1"..."9").contains($0) }) { continue }
            if width(new, look) <= room { return new }
        }
        return text
    }

    private func signs(_ look: CellLook, _ room: Double) -> String {
        let one = max(width("#", look), 1)
        return String(repeating: "#", count: min(max(Int(room / one), 1), 255))
    }

    /// Takes the empty cells beside a text.
    private func widened(
        _ box: SheetBox, _ side: Side, by missing: Double, _ cell: CellPosition, _ row: Row
    ) -> SheetBox {
        var box = box
        let isBoth = side == .center, column = cell.column
        func isFree(_ column: Int) -> Bool {
            guard row[column]?.value.isEmpty ?? true else { return false }
            return !isMerged(CellPosition(row: cell.row, column: column))
        }
        if side != .right {
            var missing = isBoth ? missing / 2 : missing, next = column + 1
            while missing > 0, next < CellPosition.columns, next <= column + Self.farthest, isFree(next) {
                let size = columns.size(of: next)
                box.width += size
                (missing, next) = (missing - size, next + 1)
            }
        }
        if side != .left {
            var missing = isBoth ? missing / 2 : missing, next = column - 1
            while missing > 0, next >= 0, next >= column - Self.farthest, isFree(next) {
                let size = columns.size(of: next)
                box.x -= size
                box.width += size
                (missing, next) = (missing - size, next - 1)
            }
        }
        return box
    }
}

extension SheetCellPlan {
    /// Long texts can reach into columns behind the last cell. On paper they would be cut off there.
    static func withLongTexts(_ used: CellRange, of shown: ShownSheet, width: @escaping Width) throws -> CellRange {
        let rowsAtOnce = 500
        var last = used.columns.upperBound
        for first in stride(from: used.rows.lowerBound, through: used.rows.upperBound, by: rowsAtOnce) {
            try Task.checkCancellation()
            let rows = first...min(first + rowsAtOnce - 1, used.rows.upperBound)
            let plan = SheetCellPlan(CellRange(rows: rows, columns: used.columns), of: shown, width: width)
            for piece in plan.pieces where piece.room != piece.box {
                // The edge itself already belongs to the next column.
                last = max(last, shown.columns.index(at: piece.room.x + piece.room.width - 0.01))
            }
        }
        return CellRange(rows: used.rows, columns: used.columns.lowerBound...last)
    }
}

extension CellValue {
    var isText: Bool { if case .text = self { true } else { false } }
}
