import FormulaCore

/// Where the rows or the columns of a sheet are, in points from the edge. Most of them have the usual size, so only the
/// others are kept.
public struct SheetAxis: Equatable, Sendable {
    /// Rows or columns next to each other with the same size, which is not the usual one.
    private struct Run: Equatable, Sendable {
        let indices: ClosedRange<Int>
        let size: Double
        let start: Double

        var end: Double { start + Double(indices.count) * size }
    }

    public let count: Int
    public let standard: Double
    private let runs: [Run]
    /// The length of everything together.
    public let length: Double

    /// - Parameter sizes: from the first to the last, none twice.
    init(count: Int, standard: Double, sizes: [(indices: ClosedRange<Int>, size: Double)]) {
        var runs: [Run] = [], next = 0, position = 0.0
        for (indices, size) in sizes where indices.lowerBound >= next && indices.upperBound < count {
            position += Double(indices.lowerBound - next) * standard
            let run = Run(indices: indices, size: size, start: position)
            runs.append(run)
            position = run.end
            next = indices.upperBound + 1
        }
        self.count = count
        self.standard = standard
        self.runs = runs
        length = position + Double(count - next) * standard
    }

    /// The last run that begins at or before an index.
    private func run(before index: Int) -> Run? {
        var low = 0, high = runs.count
        while low < high {
            let middle = (low + high) / 2
            if runs[middle].indices.lowerBound <= index { low = middle + 1 } else { high = middle }
        }
        return low > 0 ? runs[low - 1] : nil
    }

    /// Where a row or column begins. The number behind the last one gives the end.
    public func start(of index: Int) -> Double {
        guard let run = run(before: index) else { return Double(index) * standard }
        if run.indices.contains(index) { return run.start + Double(index - run.indices.lowerBound) * run.size }
        return run.end + Double(index - run.indices.upperBound - 1) * standard
    }

    public func size(of index: Int) -> Double {
        guard let run = run(before: index), run.indices.contains(index) else { return standard }
        return run.size
    }

    public func end(of index: Int) -> Double { start(of: index) + size(of: index) }

    /// The row or column at a position. Hidden ones are never meant, unless there is nothing else.
    public func index(at position: Double) -> Int {
        guard position > 0 else { return firstShown(from: 0, step: 1) ?? 0 }
        guard position < length else { return firstShown(from: count - 1, step: -1) ?? count - 1 }
        var low = 0, high = runs.count
        while low < high {
            let middle = (low + high) / 2
            if runs[middle].start <= position { low = middle + 1 } else { high = middle }
        }
        var index = position, first = 0, size = standard
        if low > 0 {
            let run = runs[low - 1]
            if position < run.end {
                (index, first, size) = (position - run.start, run.indices.lowerBound, run.size)
            } else {
                (index, first) = (position - run.end, run.indices.upperBound + 1)
            }
        }
        guard size > 0 else { return firstShown(from: first, step: 1) ?? first }
        return min(first + Int(index / size), count - 1)
    }

    /// The next one that can be seen.
    public func firstShown(from index: Int, step: Int) -> Int? {
        var index = index
        while index >= 0, index < count {
            if size(of: index) > 0 { return index }
            guard let run = run(before: index), run.indices.contains(index) else { return nil }
            index = step > 0 ? run.indices.upperBound + 1 : run.indices.lowerBound - 1
        }
        return nil
    }

    /// Everything that is at least partly between two positions.
    public func indices(from start: Double, to end: Double) -> ClosedRange<Int> {
        let first = index(at: start)
        return first...max(first, index(at: max(start, end - 0.001)))
    }
}

extension Sheet {
    public var columnAxis: SheetAxis {
        let runs = columnRuns.sorted { $0.columns.lowerBound < $1.columns.lowerBound }
        return SheetAxis(
            count: CellPosition.columns, standard: standardColumnWidth,
            sizes: runs.map { ($0.columns, $0.isHidden ? 0 : $0.width) }
        )
    }

    /// - Parameter fitting: the heights that rows without an own one need for their text.
    public func rowAxis(fitting: [Int: Double] = [:]) -> SheetAxis {
        let standard = standardRowHeight
        var sizes: [(indices: ClosedRange<Int>, size: Double)] = []
        grid.forEachRow { number, row in
            let size = isHidden(row) ? 0 : height(of: row) ?? fitting[number] ?? standard
            guard size != standard else { return }
            if let last = sizes.last, last.size == size, last.indices.upperBound == number - 1 {
                sizes[sizes.count - 1].indices = last.indices.lowerBound...number
            } else {
                sizes.append((number...number, size))
            }
        }
        return SheetAxis(count: CellPosition.rows, standard: standard, sizes: sizes)
    }
}

/// An area on a sheet, in points from its upper left corner.
public struct SheetBox: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}
