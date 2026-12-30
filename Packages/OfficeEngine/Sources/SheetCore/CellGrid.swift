import FormulaCore
import OOXMLCore

/// The formula of a cell, as the file has it.
public final class CellFormula: Hashable, Sendable {
    /// Without the "=" in front.
    public let text: String
    /// For all cells of this area at once. Also the answers of functions that fill more than one cell.
    public let array: CellRange?
    /// What else the file says about it.
    let attributes: [XMLAttribute]

    public init(_ text: String, array: CellRange? = nil, attributes: [XMLAttribute] = []) {
        self.text = text
        self.array = array
        self.attributes = attributes
    }

    /// Tables that try out different values, for which there is no text.
    var isDataTable: Bool { attributes.contains(XMLAttribute("t", "dataTable")) }

    public static func == (left: CellFormula, right: CellFormula) -> Bool {
        left === right || left.text == right.text && left.array == right.array && left.attributes == right.attributes
    }

    public func hash(into hasher: inout Hasher) { hasher.combine(text) }
}

/// What a cell has in the file besides its value, and this app does not know.
final class CellExtras: Hashable, Sendable {
    let attributes: [XMLAttribute]
    let children: [XMLElement]

    init(attributes: [XMLAttribute], children: [XMLElement]) {
        self.attributes = attributes
        self.children = children
    }

    static func == (left: CellExtras, right: CellExtras) -> Bool {
        left === right || left.attributes == right.attributes && left.children == right.children
    }

    func hash(into hasher: inout Hasher) { hasher.combine(attributes) }
}

public struct Cell: Hashable, Sendable {
    public internal(set) var column: Int
    /// The number of its look in the styles of the file.
    public internal(set) var look: Int
    public internal(set) var value: CellValue
    public internal(set) var formula: CellFormula?
    /// The place of its text in the list of the file. A text with several looks only lives there.
    var sharedText: Int32 = -1
    var extras: CellExtras?

    init(column: Int, look: Int = 0, value: CellValue = .empty, formula: CellFormula? = nil) {
        self.column = column
        self.look = look
        self.value = value
        self.formula = formula
    }

    /// Without value and formula.
    public var isBlank: Bool { value.isEmpty && formula == nil }
}

public struct Row: Hashable, Sendable {
    /// In the order of the columns.
    public internal(set) var cells: [Cell] = []
    /// Height, look and more, as in the file, without the number.
    var attributes: [XMLAttribute] = []

    init() {}

    /// Where the cell of a column is, or would have to be.
    func place(of column: Int) -> (index: Int, isThere: Bool) {
        // Most rows have no gaps.
        if column < cells.count, cells[column].column == column { return (column, true) }
        var low = 0, high = cells.count
        while low < high {
            let middle = (low + high) / 2
            if cells[middle].column < column { low = middle + 1 } else { high = middle }
        }
        return (low, low < cells.count && cells[low].column == column)
    }

    public subscript(column: Int) -> Cell? {
        let (index, isThere) = place(of: column)
        return isThere ? cells[index] : nil
    }

    subscript(attribute name: String) -> String? {
        get { attributes.first { $0.name == name }?.value }
        set {
            attributes.removeAll { $0.name == name }
            if let newValue { attributes.append(XMLAttribute(name, newValue)) }
        }
    }

    var isEmpty: Bool { cells.isEmpty && attributes.isEmpty }

    /// The columns whose value or formula is not the same.
    fileprivate func columnsOfOtherContent(in other: Row) -> [Int] {
        if cells == other.cells { return [] }
        var columns = Set<Int>()
        for cell in cells { columns.insert(cell.column) }
        for cell in other.cells { columns.insert(cell.column) }
        return columns.filter { column in
            let left = self[column], right = other[column]
            let leftValue = left?.value ?? .empty, rightValue = right?.value ?? .empty
            return leftValue != rightValue || left?.formula != right?.formula
        }
    }
}

/// All cells of a sheet.
///
/// The rows lie in blocks. A copy of the whole grid shares every block that nobody changes, so that the steps back
/// need little room, and it is quick to see what is different.
public struct CellGrid: Sendable {
    static let blockBits = 7
    private static let blockSize = 1 << blockBits

    private struct Block: Sendable {
        var rows: [Row?] = Array(repeating: nil, count: CellGrid.blockSize)
        /// Two blocks with the same stamp are the same.
        var stamp = 0
    }

    private var blocks: [Block?] = []

    public init() {}

    // MARK: Reading

    public subscript(row row: Int) -> Row? {
        let block = row >> Self.blockBits
        return block < blocks.count ? blocks[block]?.rows[row & (Self.blockSize - 1)] : nil
    }

    public subscript(cell: CellPosition) -> Cell? { self[row: cell.row]?[cell.column] }

    /// Every row that is there, from top to bottom.
    public func forEachRow(in range: ClosedRange<Int>? = nil, _ body: (Int, Row) throws -> Void) rethrows {
        let first = range?.lowerBound ?? 0, last = min(range?.upperBound ?? .max, blocks.count * Self.blockSize - 1)
        var row = first
        while row <= last {
            guard let block = blocks[row >> Self.blockBits] else {
                row = ((row >> Self.blockBits) + 1) << Self.blockBits
                continue
            }
            if let found = block.rows[row & (Self.blockSize - 1)] { try body(row, found) }
            row += 1
        }
    }

    public func forEachCell(in range: CellRange, _ body: (CellPosition, Cell) throws -> Void) rethrows {
        try forEachRow(in: range.rows) { number, row in
            var index = row.place(of: range.columns.lowerBound).index
            while index < row.cells.count, row.cells[index].column <= range.columns.upperBound {
                try body(CellPosition(row: number, column: row.cells[index].column), row.cells[index])
                index += 1
            }
        }
    }

    /// The number of rows and columns up to the last cell that is not blank.
    public private(set) var extent: (rows: Int, columns: Int) = (0, 0)

    /// The cells whose content is different in another grid that was once a copy of this one, and whether other rows
    /// are hidden.
    func differences(to other: CellGrid) -> (cells: [CellPosition], hasOtherRows: Bool) {
        var different: [CellPosition] = [], hasOtherRows = false
        for index in 0..<max(blocks.count, other.blocks.count) {
            let one: Block? = index < blocks.count ? blocks[index] : nil
            let two: Block? = index < other.blocks.count ? other.blocks[index] : nil
            if one?.stamp == two?.stamp { continue }
            for place in 0..<Self.blockSize {
                let before: Row = one?.rows[place] ?? Row(), after: Row = two?.rows[place] ?? Row()
                if before[attribute: "hidden"] != after[attribute: "hidden"] { hasOtherRows = true }
                let row = (index << Self.blockBits) + place
                for column in before.columnsOfOtherContent(in: after) {
                    different.append(CellPosition(row: row, column: column))
                }
            }
        }
        return (different, hasOtherRows)
    }

    // MARK: Changing

    /// - Parameter change: gets an empty row when there is none.
    public mutating func changeRow(_ row: Int, _ change: (inout Row) -> Void) {
        let block = row >> Self.blockBits, place = row & (Self.blockSize - 1)
        if block >= blocks.count { blocks += Array(repeating: nil, count: block + 1 - blocks.count) }
        if blocks[block] == nil { blocks[block] = Block() }
        // The row leaves its place for a moment, so that its cells are not copied.
        var changed = blocks[block]?.rows[place] ?? Row()
        blocks[block]?.rows[place] = nil
        change(&changed)
        if let last = changed.cells.last(where: { !$0.isBlank }) {
            extent = (max(extent.rows, row + 1), max(extent.columns, last.column + 1))
        }
        blocks[block]?.rows[place] = changed.isEmpty ? nil : changed
        // Two copies of a grid can be changed at the same time, so the numbers never repeat.
        blocks[block]?.stamp = Stamp.next()
    }

    /// - Parameter change: gets a new cell when there is none. A cell without anything is removed.
    public mutating func change(_ cell: CellPosition, _ change: (inout Cell) -> Void) {
        changeRow(cell.row) { row in
            let (index, isThere) = row.place(of: cell.column)
            if !isThere { row.cells.insert(Cell(column: cell.column, look: -1), at: index) }
            change(&row.cells[index])
            let changed = row.cells[index]
            if changed.look < 0 {
                if changed.isBlank { row.cells.remove(at: index) } else { row.cells[index].look = 0 }
            }
        }
    }

    /// Puts rows in, or takes them out.
    mutating func shiftRows(at place: Int, by count: Int) {
        var new = CellGrid()
        forEachRow { number, row in
            if count < 0, number >= place, number < place - count { return }
            let target = number >= place ? number + count : number
            if target < CellPosition.rows { new.changeRow(target) { $0 = row } }
        }
        self = new
    }

    mutating func shiftColumns(at place: Int, by count: Int) {
        var new = CellGrid()
        forEachRow { number, row in
            var shifted = row
            shifted.cells = row.cells.compactMap { cell in
                if count < 0, cell.column >= place, cell.column < place - count { return nil }
                var cell = cell
                if cell.column >= place { cell.column += count }
                return cell.column < CellPosition.columns ? cell : nil
            }
            if !shifted.isEmpty { new.changeRow(number) { $0 = shifted } }
        }
        self = new
    }

    /// The number of cells with something in them.
    public var count: Int {
        var count = 0
        forEachRow { _, row in count += row.cells.count { !$0.isBlank } }
        return count
    }
}
