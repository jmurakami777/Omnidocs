/// Finds all formulas that look at a cell.
///
/// Every area lies in at most four blocks of 2ⁿ rows and 2ᵐ columns that are not smaller than the area itself.
/// For a cell, one block of each size that is in use has to be looked up, however many formulas there are.
struct InputIndex {
    private struct Size: Hashable {
        let sheet, rowBits, columnBits: Int
    }

    private var blocks: [UInt64: [Int32]] = [:]
    private var sizes: [Size: Int] = [:]
    private var sizesOfSheet: [Int: [Size]] = [:]

    mutating func add(_ formula: Int32, _ areas: [CellArea]) {
        for area in areas {
            let size = Self.size(of: area)
            for key in Self.keys(of: area, size) { blocks[key, default: []].append(formula) }
            sizes[size, default: 0] += 1
            if sizes[size] == 1 { sizesOfSheet[area.sheet, default: []].append(size) }
        }
    }

    mutating func remove(_ formula: Int32, _ areas: [CellArea]) {
        for area in areas {
            let size = Self.size(of: area)
            for key in Self.keys(of: area, size) {
                guard let place = blocks[key]?.lastIndex(of: formula) else { continue }
                blocks[key]?.remove(at: place)
                if blocks[key]?.isEmpty == true { blocks[key] = nil }
            }
            sizes[size, default: 0] -= 1
            if sizes[size] == 0 {
                sizes[size] = nil
                sizesOfSheet[area.sheet]?.removeAll { $0 == size }
            }
        }
    }

    /// Every formula that could look at this cell. Some do not, and some come more than once.
    func forEach(_ sheet: Int, _ cell: CellPosition, _ body: (Int32) -> Void) {
        for size in sizesOfSheet[sheet] ?? [] {
            let key = Self.key(size, cell.row >> size.rowBits, cell.column >> size.columnBits)
            for formula in blocks[key] ?? [] { body(formula) }
        }
    }

    private static func size(of area: CellArea) -> Size {
        Size(sheet: area.sheet, rowBits: bits(area.range.rows.count), columnBits: bits(area.range.columns.count))
    }

    /// The smallest n for which 2ⁿ is not less than the number.
    private static func bits(_ count: Int) -> Int { count <= 1 ? 0 : Int.bitWidth - (count - 1).leadingZeroBitCount }

    private static func keys(of area: CellArea, _ size: Size) -> [UInt64] {
        let rows = area.range.rows, columns = area.range.columns
        var keys: [UInt64] = []
        for row in rows.lowerBound >> size.rowBits...rows.upperBound >> size.rowBits {
            for column in columns.lowerBound >> size.columnBits...columns.upperBound >> size.columnBits {
                keys.append(key(size, row, column))
            }
        }
        return keys
    }

    /// 16 bits for the sheet, 5 and 4 for the size, 21 and 15 for the place.
    private static func key(_ size: Size, _ row: Int, _ column: Int) -> UInt64 {
        var key = UInt64(truncatingIfNeeded: size.sheet & 0xFFFF)
        key = key << 5 | UInt64(size.rowBits)
        key = key << 4 | UInt64(size.columnBits)
        key = key << 21 | UInt64(row)
        return key << 15 | UInt64(column)
    }
}
