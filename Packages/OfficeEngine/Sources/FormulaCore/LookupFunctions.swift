/// Finds a value in a single row or column.
struct Finder {
    enum Match { case exact, wildcards, orLess, orMore }

    let line: CellBlock
    let cache: LookupCache

    /// - Returns: the place, counted from 0.
    func first(_ value: CellValue, _ match: Match, fromEnd: Bool = false) -> Int? {
        let wanted: CellValue = value.isEmpty ? .number(0) : value
        if match == .wildcards, case .text(let pattern) = wanted, case let words = Wildcards(pattern), !words.isPlain {
            return places(fromEnd).first { if case .text(let text) = line[$0] { words.matches(text) } else { false } }
        }
        if !fromEnd, let known = cache.first(wanted, in: line) {
            if let place = known { return place }
        } else if let place = places(fromEnd).first(where: { !line[$0].isEmpty && line[$0].isSame(as: wanted) }) {
            return place
        }
        guard match == .orLess || match == .orMore else { return nil }
        return nearest(to: wanted, isLess: match == .orLess, places(fromEnd))
    }

    private func places(_ fromEnd: Bool) -> [Int] {
        fromEnd ? Array((0..<line.usedCount).reversed()) : Array(0..<line.usedCount)
    }

    private func nearest(to wanted: CellValue, isLess: Bool, _ places: [Int]) -> Int? {
        var best: Int?
        for place in places {
            let value = line[place]
            guard value.hasKind(of: wanted), let order = value.compared(to: wanted), isLess ? order < 0 : order > 0
            else { continue }
            if let best, let order = value.compared(to: line[best]), isLess ? order <= 0 : order >= 0 { continue }
            best = place
        }
        return best
    }

    /// In a list that begins with the smallest: the last one that is not larger. Other kinds of values are left out.
    func last(notAbove value: CellValue) -> Int? {
        let wanted: CellValue = value.isEmpty ? .number(0) : value
        var low = 0, high = line.usedCount - 1, best: Int?
        while low <= high {
            let middle = (low + high) / 2
            var place = middle
            while place <= high, !line[place].hasKind(of: wanted) { place += 1 }
            guard place <= high, let order = line[place].compared(to: wanted) else {
                high = middle - 1
                continue
            }
            if order <= 0 {
                best = place
                low = place + 1
            } else {
                high = middle - 1
            }
        }
        return best
    }

    /// In a list that begins with the largest: the last one that is not smaller.
    func last(notBelow value: CellValue) -> Int? {
        var best: Int?
        for place in 0..<line.usedCount where line[place].hasKind(of: value) {
            guard let order = line[place].compared(to: value), order >= 0 else { break }
            best = place
            if order == 0 { break }
        }
        return best
    }
}

extension CellValue {
    fileprivate func hasKind(of other: CellValue) -> Bool {
        switch (self, other) {
        case (.number, .number), (.text, .text), (.bool, .bool): true
        default: false
        }
    }
}

extension FunctionList {
    private static let second: @Sendable (Int) -> Function.Kind = { $0 == 1 ? .area : .one }

    static func addLookup(to list: inout FunctionList) {
        list.add("VLOOKUP", 3...4, second) { try lookup($0, isVertical: true) }
        list.add("HLOOKUP", 3...4, second) { try lookup($0, isVertical: false) }
        list.add("LOOKUP", 2...3, { $0 == 0 ? .one : .all }) { arguments in
            let value = try arguments.known(0), block = try arguments.block(1)
            // One table: its first column has the values, and its last one the answers.
            let isWide = block.columns > block.rows
            let line = block.isLine ? block : isWide ? block.row(0) : block.column(0)
            guard let place = arguments.finder(line).last(notAbove: value) else { throw CellError.missing }
            if arguments.count > 2 { return try arguments.block(2)[place] }
            return block.isLine ? block[place] : isWide ? block[block.rows - 1, place] : block[place, block.columns - 1]
        }
        list.addNumber("MATCH", 2...3, second) { arguments in
            let value = try arguments.known(0), line = try arguments.block(1), type = try arguments.number(2, or: 1)
            guard line.isLine else { throw CellError.missing }
            let finder = arguments.finder(line)
            let place = type == 0 ? finder.first(value, .wildcards)
                : type > 0 ? finder.last(notAbove: value) : finder.last(notBelow: value)
            guard let place else { throw CellError.missing }
            return Double(place + 1)
        }
        list.addOperand("INDEX", 2...3, { $0 == 0 ? .area : .one }) { try index($0) }
        list.addOperand("XLOOKUP", 3...6, { $0 == 1 || $0 == 2 ? .area : .one }) { try newLookup($0) }
        addPlaces(to: &list)
    }

    private static func lookup(_ arguments: Arguments, isVertical: Bool) throws -> CellValue {
        let value = try arguments.known(0), block = try arguments.block(1), number = try arguments.whole(2)
        guard number >= 1 else { throw CellError.value }
        guard number <= (isVertical ? block.columns : block.rows) else { throw CellError.reference }
        let finder = arguments.finder(isVertical ? block.column(0) : block.row(0))
        let isSorted = try arguments.bool(3, or: true)
        guard let place = isSorted ? finder.last(notAbove: value) : finder.first(value, .wildcards) else {
            throw CellError.missing
        }
        return isVertical ? block[place, number - 1] : block[number - 1, place]
    }

    private static func index(_ arguments: Arguments) throws -> Operand {
        let block = try arguments.block(0)
        var row = try arguments.whole(1), column = try arguments.whole(2)
        if arguments.count == 2 {
            if block.rows == 1 { (row, column) = (1, row) } else if block.columns > 1 { throw CellError.reference }
        }
        guard row >= 0, column >= 0 else { throw CellError.value }
        guard row <= block.rows, column <= block.columns else { throw CellError.reference }
        // 0 stands for all of them.
        return block.part(
            rows: row == 0 ? 0..<block.rows : row - 1..<row,
            columns: column == 0 ? 0..<block.columns : column - 1..<column
        )
    }

    private static func newLookup(_ arguments: Arguments) throws -> Operand {
        let value = try arguments.known(0), line = try arguments.block(1), answers = try arguments.block(2)
        let isVertical = line.columns == 1
        guard line.isLine, isVertical ? line.rows == answers.rows : line.columns == answers.columns else {
            throw CellError.value
        }
        let match: Finder.Match = switch try arguments.has(4) ? arguments.whole(4) : 0 {
        case 0: .exact
        case -1: .orLess
        case 1: .orMore
        case 2: .wildcards
        default: throw CellError.value
        }
        let isFromEnd = try arguments.has(5) && arguments.whole(5) < 0
        guard let place = arguments.finder(line).first(value, match, fromEnd: isFromEnd) else {
            guard arguments.has(3) else { throw CellError.missing }
            return .value(try arguments.value(3))
        }
        return isVertical ? answers.part(rows: place..<place + 1, columns: 0..<answers.columns)
            : answers.part(rows: 0..<answers.rows, columns: place..<place + 1)
    }

    // MARK: Where cells are

    private static func addPlaces(to list: inout FunctionList) {
        list.addOperand("ROW", 0...1, { _ in .area }) { arguments in
            guard arguments.count > 0 else { return .value(.number(Double(arguments.context.cell.row + 1))) }
            let rows = try arguments.area(0).range.rows
            let values = rows.map { CellValue.number(Double($0 + 1)) }
            return .table(ValueTable(rows: rows.count, columns: 1, values: values))
        }
        list.addOperand("COLUMN", 0...1, { _ in .area }) { arguments in
            guard arguments.count > 0 else { return .value(.number(Double(arguments.context.cell.column + 1))) }
            let columns = try arguments.area(0).range.columns
            let values = columns.map { CellValue.number(Double($0 + 1)) }
            return .table(ValueTable(rows: 1, columns: columns.count, values: values))
        }
        list.addNumber("ROWS", 1...1, { _ in .area }) { Double(try $0.block(0).rows) }
        list.addNumber("COLUMNS", 1...1, { _ in .area }) { Double(try $0.block(0).columns) }
        list.addText("ADDRESS", 2...5) { arguments in
            let row = try arguments.whole(0), column = try arguments.whole(1), kind = try arguments.whole(2, or: 1)
            guard (1...CellPosition.rows).contains(row), (1...CellPosition.columns).contains(column) else {
                throw CellError.value
            }
            // The other way to name cells is not known here.
            guard (1...4).contains(kind), try arguments.bool(3, or: true) else { throw CellError.value }
            let corner = CellReference.Corner(
                row: row - 1, column: column - 1, isRowFixed: kind < 3, isColumnFixed: kind.isMultiple(of: 2) == false
            )
            return CellReference(sheet: arguments.has(4) ? try arguments.text(4) : nil, start: corner).text
        }
        list.add("HYPERLINK", 1...2) { try $0.value($0.count - 1) }
    }
}

extension Arguments {
    fileprivate func finder(_ line: CellBlock) -> Finder { Finder(line: line, cache: context.cache) }

    /// What somebody looks for. An error is passed on.
    fileprivate func known(_ index: Int) throws -> CellValue {
        let value = try value(index)
        if case .error(let error) = value { throw error }
        return value
    }
}
