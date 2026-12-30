#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import FormulaCore
import OOXMLCore

/// How a sheet looks on paper, as its author has set it. All sizes are in points.
public struct SheetPrintSetup: Equatable, Sendable {
    public struct Margins: Equatable, Sendable {
        public var left = 50.4, right = 50.4, top = 54.0, bottom = 54.0
    }

    public enum Size: Equatable, Sendable {
        /// 1 is the size in the file.
        case scale(Double)
        /// Not more pages than this beside and below each other. Nil: as many as needed.
        case pages(across: Int?, down: Int?)
        /// The author has not said anything: the columns fit onto one page if they stay readable.
        case automatic
    }

    /// The page, with the longer side where it belongs.
    public internal(set) var paper = CGSize(width: 595.3, height: 841.9)
    public internal(set) var margins = Margins()
    public internal(set) var size = Size.automatic
    public internal(set) var isLandscape = false
    public internal(set) var showsGridLines = false
    public internal(set) var isCentered = false
    /// Empty: everything that has something in it.
    public internal(set) var areas: [CellRange] = []
    /// They come back on every page.
    public internal(set) var titleRows: ClosedRange<Int>?
    public internal(set) var titleColumns: ClosedRange<Int>?
    /// The first rows and columns of new pages.
    public internal(set) var rowBreaks: Set<Int> = []
    public internal(set) var columnBreaks: Set<Int> = []
    public internal(set) var goesAcrossFirst = false

    /// Width and height of the usual papers, by their number in the file.
    private static let papers: [String: (Double, Double)] = [
        "1": (612, 792), "3": (792, 1_224), "4": (1_224, 792), "5": (612, 1_008), "7": (522, 756),
        "8": (841.9, 1_190.6), "9": (595.3, 841.9), "11": (419.5, 595.3), "12": (728.5, 1_031.8), "13": (515.9, 728.5),
    ]

    public init() {}

    init(_ sheet: Sheet, names: [Workbook.Name]) {
        let root = sheet.root
        if let margins = root.first("pageMargins") {
            func points(_ name: String, _ usual: Double) -> Double {
                guard let inches = margins[name].flatMap({ Double($0) }), inches.isFinite else { return usual }
                return min(max(inches * 72, 0), 250)
            }
            let usual = self.margins
            self.margins = Margins(
                left: points("left", usual.left), right: points("right", usual.right), top: points("top", usual.top),
                bottom: points("bottom", usual.bottom)
            )
        }
        if let page = root.first("pageSetup") {
            let side = Self.papers[page["paperSize"] ?? "9"] ?? (595.3, 841.9)
            isLandscape = page["orientation"] == "landscape"
            paper = isLandscape ? CGSize(width: side.1, height: side.0) : CGSize(width: side.0, height: side.1)
            goesAcrossFirst = page["pageOrder"] == "overThenDown"
            size = .scale(min(max((page["scale"].flatMap { Double($0) } ?? 100) / 100, 0.1), 4))
            if ["1", "true"].contains(root.at("sheetPr", "pageSetUpPr")?["fitToPage"]) {
                func count(_ name: String) -> Int? {
                    let count = page[name].flatMap { Int($0) } ?? 1
                    return count > 0 ? count : nil
                }
                size = .pages(across: count("fitToWidth"), down: count("fitToHeight"))
            }
        }
        let options = root.first("printOptions")
        showsGridLines = ["1", "true"].contains(options?["gridLines"])
        isCentered = ["1", "true"].contains(options?["horizontalCentered"])
        rowBreaks = Self.breaks(root.first("rowBreaks"))
        columnBreaks = Self.breaks(root.first("colBreaks"))
        for name in names where name.sheet == sheet.id {
            let ranges = Self.ranges(name.text)
            switch name.name.lowercased() {
            case "_xlnm.print_area": areas = ranges
            case "_xlnm.print_titles":
                titleRows = ranges.first { $0.isWholeRows }?.rows
                titleColumns = ranges.first { $0.isWholeColumns }?.columns
            default: break
            }
        }
    }

    private static func breaks(_ list: XMLElement?) -> Set<Int> {
        Set((list?.all("brk") ?? []).compactMap { $0["id"].flatMap { Int($0) } }.filter { $0 > 0 })
    }

    /// Such as "'My sheet'!$A$1:$C$9,'My sheet'!$E$1:$F$9".
    private static func ranges(_ text: String) -> [CellRange] {
        var parts = [""], isQuoted = false
        for letter in text {
            if letter == "'" { isQuoted.toggle() }
            if letter == ",", !isQuoted { parts.append("") } else { parts[parts.count - 1].append(letter) }
        }
        return parts.compactMap { CellReference($0)?.range }
    }
}

extension Workbook {
    public func printSetup(of id: Int) -> SheetPrintSetup {
        sheet(id).map { SheetPrintSetup($0, names: names) } ?? SheetPrintSetup()
    }

    /// All cells with a content, a color or a line. Nil for an empty sheet.
    public func printedCells(of id: Int) -> CellRange? {
        guard let sheet = sheet(id) else { return nil }
        let looks = styles.looks
        let painted = Set(looks.indices.filter { looks[$0].fill != nil || !looks[$0].lines.isEmpty })
        var rows: ClosedRange<Int>?, columns: ClosedRange<Int>?
        sheet.grid.forEachRow { number, row in
            for cell in row.cells where !cell.isBlank || painted.contains(cell.look) {
                rows = min(rows?.lowerBound ?? number, number)...number
                let old = columns ?? cell.column...cell.column
                columns = min(old.lowerBound, cell.column)...max(old.upperBound, cell.column)
            }
        }
        guard let rows, let columns else { return nil }
        // A table begins at the corner of the paper, as in Excel.
        return CellRange(rows: 0...rows.upperBound, columns: 0...columns.upperBound)
    }
}

/// Which cells stand on which page.
public struct SheetPrintPlan: Equatable, Sendable {
    public struct Page: Equatable, Sendable {
        public let cells: CellRange
        /// Nothing when these pages already begin with them.
        public let titleRows: ClosedRange<Int>?
        public let titleColumns: ClosedRange<Int>?
        public let scale: Double
    }

    public let paper: CGSize
    public private(set) var pages: [Page] = []

    /// Smaller letters could not be read.
    private static let leastAutomatic = 0.55
    private static let least = 0.1
    static let mostPages = 5_000

    /// - Parameter used: everything that has something in it. Nil: an empty sheet, which has no pages.
    public init(
        _ setup: SheetPrintSetup, used: CellRange?, columns: SheetAxis, rows: SheetAxis
    ) throws(OfficeError) {
        var setup = setup
        var areas: [CellRange] = []
        for area in setup.areas.isEmpty ? [used].compactMap(\.self) : setup.areas {
            // Whole columns end where the last text is.
            var area = area
            if area.isWholeColumns { area.rows = 0...max(used?.rows.upperBound ?? 0, 0) }
            if area.isWholeRows { area.columns = 0...max(used?.columns.upperBound ?? 0, 0) }
            areas.append(area)
        }
        let margins = setup.margins
        func room(_ paper: CGSize) -> (width: Double, height: Double) {
            (max(Double(paper.width) - margins.left - margins.right, 72),
             max(Double(paper.height) - margins.top - margins.bottom, 72))
        }
        func length(_ axis: SheetAxis, _ part: ClosedRange<Int>) -> Double {
            axis.end(of: part.upperBound) - axis.start(of: part.lowerBound)
        }
        let widest = areas.map { length(columns, $0.columns) }.max() ?? 0
        if case .automatic = setup.size, widest > room(setup.paper).width, setup.paper.width < setup.paper.height {
            setup.paper = CGSize(width: setup.paper.height, height: setup.paper.width)
        }
        paper = setup.paper
        let space = room(paper)
        for area in areas {
            let scale = Self.scale(
                setup.size, width: length(columns, area.columns), height: length(rows, area.rows), space
            )
            let across = try Self.parts(
                area.columns, columns, setup.columnBreaks, room: space.width / scale, titles: setup.titleColumns
            )
            let down = try Self.parts(
                area.rows, rows, setup.rowBreaks, room: space.height / scale, titles: setup.titleRows
            )
            guard pages.count + across.count * down.count <= Self.mostPages else { throw .tooLarge }
            func add(_ row: ClosedRange<Int>, _ column: ClosedRange<Int>) {
                pages.append(Page(
                    cells: CellRange(rows: row, columns: column), titleRows: Self.titles(setup.titleRows, before: row),
                    titleColumns: Self.titles(setup.titleColumns, before: column), scale: scale
                ))
            }
            if setup.goesAcrossFirst {
                for row in down { for column in across { add(row, column) } }
            } else {
                for column in across { for row in down { add(row, column) } }
            }
        }
    }

    private static func titles(_ titles: ClosedRange<Int>?, before part: ClosedRange<Int>) -> ClosedRange<Int>? {
        guard let titles, part.lowerBound > titles.upperBound else { return nil }
        return titles
    }

    private static func scale(
        _ size: SheetPrintSetup.Size, width: Double, height: Double, _ room: (width: Double, height: Double)
    ) -> Double {
        switch size {
        case .scale(let scale): return scale
        case .automatic: return width > 0 ? min(1, max(room.width / width, leastAutomatic)) : 1
        case .pages(let across, let down):
            var scale = 1.0
            if let across, width > 0 { scale = min(scale, room.width * Double(across) / width) }
            if let down, height > 0 { scale = min(scale, room.height * Double(down) / height) }
            // Rows cannot be divided, so several pages need a little more room.
            return max((across ?? 1) * (down ?? 1) > 1 ? scale * 0.97 : scale, least)
        }
    }

    /// Divides rows or columns into pages.
    private static func parts(
        _ all: ClosedRange<Int>, _ axis: SheetAxis, _ breaks: Set<Int>, room: Double, titles: ClosedRange<Int>?
    ) throws(OfficeError) -> [ClosedRange<Int>] {
        let titleLength = titles.map { axis.end(of: $0.upperBound) - axis.start(of: $0.lowerBound) } ?? 0
        let ends = breaks.filter { $0 > all.lowerBound && $0 <= all.upperBound }.sorted()
        var parts: [ClosedRange<Int>] = [], first = all.lowerBound
        while first <= all.upperBound {
            guard parts.count < mostPages else { throw .tooLarge }
            let hasTitles = titles.map { first > $0.upperBound } ?? false
            // A title that is higher than the page leaves nothing.
            let own = hasTitles && titleLength < room * 0.8 ? room - titleLength : room
            // The last one that ends on this page. A little more is only rounding.
            var last = min(axis.index(at: axis.start(of: first) + own + 0.01), all.upperBound)
            if last > first, axis.end(of: last) > axis.start(of: first) + own + 0.01 { last -= 1 }
            if let end = ends.first(where: { $0 > first && $0 <= last }) { last = end - 1 }
            last = max(last, first)
            // Hidden rows and columns make no page of their own.
            if axis.end(of: last) > axis.start(of: first) { parts.append(first...last) }
            first = last + 1
        }
        return parts
    }
}
