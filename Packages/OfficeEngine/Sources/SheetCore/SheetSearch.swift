import Foundation
import FormulaCore

extension Workbook {
    public struct SearchOptions: Hashable, Sendable {
        public var matchesCase = false
        public var isWholeCell = false
        /// Looks into the formulas, and not at what the cells show.
        public var searchesFormulas = false

        public init() {}
    }

    /// All cells with the words, row by row.
    public func find(_ words: String, _ options: SearchOptions = SearchOptions(), in id: Int) throws -> [CellPosition] {
        guard let sheet = sheet(id), !words.isEmpty else { return [] }
        var found: [CellPosition] = []
        try sheet.grid.forEachRow { number, row in
            try Task.checkCancellation()
            for cell in row.cells where !cell.isBlank {
                let text = options.searchesFormulas ? searched(cell) : shown(cell)
                let isFound = options.isWholeCell
                    ? text.compare(words, options: options.matchesCase ? [] : .caseInsensitive) == .orderedSame
                    : text.range(of: words, options: options.matchesCase ? [] : .caseInsensitive) != nil
                if isFound { found.append(CellPosition(row: number, column: cell.column)) }
            }
        }
        return found
    }

    private func searched(_ cell: Cell) -> String {
        cell.formula.map { "=" + FormulaText.shown($0.text) } ?? cell.value.text
    }

    /// Changes the words in texts, numbers and formulas as if somebody had typed them again.
    /// - Returns: how many cells are different now.
    public mutating func replace(
        _ words: String, with new: String, _ options: SearchOptions = SearchOptions(), in cells: [CellPosition],
        of id: Int
    ) throws -> Int {
        var count = 0
        for cell in cells {
            try Task.checkCancellation()
            guard let found = sheet(id)?.grid[cell], !found.isBlank else { continue }
            let old = typed(cell, of: id)
            let text = old.replacingOccurrences(
                of: words, with: new, options: options.matchesCase ? [] : .caseInsensitive
            )
            guard text != old else { continue }
            try type(text, into: cell, of: id)
            count += 1
        }
        return count
    }
}
