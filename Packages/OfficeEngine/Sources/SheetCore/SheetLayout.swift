import Foundation
import FormulaCore
import OOXMLCore

/// Widths, heights, and what is hidden. All sizes are in points.
extension Sheet {
    /// Columns next to each other with the same width.
    public struct ColumnRun: Hashable, Sendable {
        public var columns: ClosedRange<Int>
        public var width: Double
        public var isHidden: Bool
        /// The look of cells that are not there.
        public internal(set) var look: Int
    }

    /// The width of a digit in the usual font, in the dots that Excel counts with.
    private static let digit = 7.0
    private static let pointsForDot = 0.75
    public static let widestColumn = 1_340.0
    public static let highestRow = 409.0

    private static func points(forWidth width: Double) -> Double {
        let points = ((256 * width + (128 / digit).rounded(.down)) / 256 * digit).rounded(.down) * pointsForDot
        return min(max(points, 0), widestColumn)
    }

    private static func width(forPoints points: Double) -> Double {
        ((points / pointsForDot) / digit * 256).rounded(.down) / 256
    }

    public var standardColumnWidth: Double {
        let format = root.first("sheetFormatPr")
        if let width = format?.decimal("defaultColWidth") {
            return Self.points(forWidth: width)
        }
        let digits = format?.decimal("baseColWidth") ?? 8
        // Excel rounds up to 8 dots.
        let points = ((digits * Self.digit + 5) / 8).rounded(.up) * 8 * Self.pointsForDot
        return min(max(points, 0), Self.widestColumn)
    }

    public var standardRowHeight: Double {
        let format = root.first("sheetFormatPr")
        if format?["zeroHeight"] == "1" { return 0 }
        return Self.height(format?["defaultRowHeight"]) ?? 15
    }

    private static func height(_ text: String?) -> Double? {
        text.flatMap { FileNumber.decimal($0) }.map { min(max($0, 0), highestRow) }
    }

    /// Only columns that are not as usual, from left to right.
    public var columnRuns: [ColumnRun] {
        (root.first("cols")?.all("col") ?? []).compactMap { column in
            guard let first = column.whole("min"),
                let last = column.whole("max"),
                first > 0, first <= last, last <= CellPosition.columns else { return nil }
            let width = column.decimal("width").map(Self.points) ?? standardColumnWidth
            return ColumnRun(
                columns: first - 1...last - 1, width: width, isHidden: column["hidden"] == "1" || width == 0,
                look: column.whole("style") ?? 0
            )
        }
    }

    /// Nil: as usual.
    public func height(of row: Row) -> Double? { Self.height(row[attribute: "ht"]) }
    public func isHidden(_ row: Row) -> Bool { ["1", "true"].contains(row[attribute: "hidden"]) }
    public func isHidden(row: Int) -> Bool { grid[row: row].map(isHidden) ?? false }

    /// Where the rows that are hidden are hidden by a filter.
    var filteredAreas: [CellRange] {
        let filters = tables.compactMap(\.filter) + root.all("autoFilter")
        return filters.filter { $0.first("filterColumn") != nil }.compactMap { $0["ref"].flatMap { CellRange($0) } }
    }

    /// The look of all cells of a row that are not there. Nil: as their column.
    public func look(of row: Row) -> Int? {
        row[attribute: "customFormat"] == "1" ? row[attribute: "s"].flatMap { FileNumber.whole($0) } : nil
    }

    /// The look of a cell, also of one that is not there.
    public func look(at cell: CellPosition) -> Int {
        let row = grid[row: cell.row]
        if let found = row?[cell.column] { return found.look }
        if let look = row.flatMap(look(of:)) { return look }
        return columnRuns.first { $0.columns.contains(cell.column) }?.look ?? 0
    }

    // MARK: Changing

    /// - Parameter width: 0 hides the columns.
    mutating func setWidth(_ width: Double, ofColumns columns: ClosedRange<Int>) {
        let digits = Self.width(forPoints: min(max(width, 0), Self.widestColumn))
        changeColumns(columns) { column in
            if width > 0 {
                column["width"] = "\(digits)"
                column["customWidth"] = "1"
                column["hidden"] = nil
            } else {
                column["hidden"] = "1"
            }
        }
    }

    mutating func showColumns(_ columns: ClosedRange<Int>) {
        let standard = Self.width(forPoints: standardColumnWidth)
        changeColumns(columns) { column in
            column["hidden"] = nil
            if column.decimal("width") == 0 { column["width"] = "\(standard)" }
        }
    }

    /// - Parameter change: gets one element for each group of columns that were the same before.
    mutating func changeColumns(_ columns: ClosedRange<Int>, _ change: (inout XMLElement) -> Void) {
        let standard = Self.width(forPoints: standardColumnWidth)
        let usual = XMLElement("col", ["min": nil, "max": nil, "width": "\(standard)"])
        let wanted = columns.lowerBound + 1...columns.upperBound + 1
        var new: [(first: Int, element: XMLElement)] = [], next = wanted.lowerBound
        func add(_ element: XMLElement, _ first: Int, _ last: Int, isChanged: Bool) {
            guard first <= last else { return }
            var element = element
            (element["min"], element["max"]) = ("\(first)", "\(last)")
            if isChanged { change(&element) }
            new.append((first, element))
        }
        for old in root.first("cols")?.all("col") ?? [] {
            guard let first = old.whole("min"), let last = old.whole("max") else {
                continue
            }
            let start = max(first, wanted.lowerBound), end = min(last, wanted.upperBound)
            guard start <= end else {
                add(old, first, last, isChanged: false)
                continue
            }
            add(old, first, start - 1, isChanged: false)
            add(usual, next, start - 1, isChanged: true)
            add(old, start, end, isChanged: true)
            add(old, end + 1, last, isChanged: false)
            next = end + 1
        }
        add(usual, next, wanted.upperBound, isChanged: true)
        set(XMLElement("cols", [:], new.sorted { $0.first < $1.first }.map(\.element)))
    }

    /// - Parameters:
    ///   - height: 0 hides the rows.
    ///   - isFixed: it stays when the text grows.
    mutating func setHeight(_ height: Double, ofRows rows: ClosedRange<Int>, isFixed: Bool = true) {
        changeRows(rows) { row in
            guard height > 0 else {
                row[attribute: "hidden"] = "1"
                return
            }
            row[attribute: "ht"] = CSVWriter.text(of: min(height, Self.highestRow))
            row[attribute: "customHeight"] = isFixed ? "1" : nil
            row[attribute: "hidden"] = nil
        }
    }

    mutating func showRows(_ rows: ClosedRange<Int>) {
        for number in rows where isHidden(row: number) {
            grid.changeRow(number) { $0[attribute: "hidden"] = nil }
        }
    }

    mutating func changeRows(_ rows: ClosedRange<Int>, _ change: (inout Row) -> Void) {
        for number in rows { grid.changeRow(number, change) }
    }
}
