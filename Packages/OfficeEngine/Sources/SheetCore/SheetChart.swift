import Foundation
import FormulaCore
import OOXMLCore

/// A chart. It names the cells with its numbers, and never has numbers of its own.
public struct SheetChart: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable { case columns, bars, line, pie }
    /// How several rows of numbers share a column or bar.
    public enum Grouping: String, Sendable { case clustered, stacked, percentStacked }

    public struct Series: Hashable, Sendable {
        /// Without the "=" in front, such as "Sheet1!$B$2:$B$9".
        public var values: String
        public var categories: String?
        /// The cell with the name.
        public var name: String?
        /// A name that somebody has typed.
        public var typedName: String?
        public var color: SheetColor?

        public init(values: String, categories: String? = nil, name: String? = nil) {
            self.values = values
            self.categories = categories
            self.name = name
        }
    }

    public var kind: Kind
    public var grouping = Grouping.clustered
    /// A pie with a hole.
    public var isRing = false
    /// Nil: the name of the only series, or nothing.
    public var title: String?
    public var hidesTitle = false
    public var showsLegend = true
    public var series: [Series]
    /// Hidden rows and columns count too.
    var showsHiddenCells = false

    public init(kind: Kind, title: String? = nil, series: [Series]) {
        self.kind = kind
        self.title = title
        self.series = series
    }
}

// MARK: Reading

extension SheetChart {
    static let plots: [String: Kind] = [
        "c:barChart": .columns, "c:bar3DChart": .columns, "c:lineChart": .line, "c:line3DChart": .line,
        "c:pieChart": .pie, "c:pie3DChart": .pie, "c:doughnutChart": .pie,
    ]

    /// Nil: a kind of chart that the app does not show, or several in one.
    init?(_ xml: XMLElement) {
        guard let chart = xml.first("c:chart"), let area = chart.first("c:plotArea") else { return nil }
        let plots = area.elements.filter { $0.name.hasSuffix("Chart") }
        guard plots.count == 1, let plot = plots.first, let kind = Self.plots[plot.name] else { return nil }
        let isLying = plot.first("c:barDir")?["val"] == "bar"
        self.init(kind: kind == .columns && isLying ? .bars : kind, series: plot.all("c:ser").compactMap(Series.init))
        guard !series.isEmpty else { return nil }
        grouping = plot.first("c:grouping")?["val"].flatMap(Grouping.init) ?? .clustered
        isRing = plot.name == "c:doughnutChart"
        title = chart.first("c:title").flatMap { Self.text(of: $0.first("c:tx")) }
        // Without a word about it, a single series gives its name.
        let isRemoved = chart.first("c:title") == nil && chart.first("c:autoTitleDeleted")?["val"] == "1"
        hidesTitle = title == nil && (isRemoved || series.count > 1)
        showsLegend = chart.first("c:legend") != nil
        showsHiddenCells = chart.first("c:plotVisOnly")?["val"] == "0"
    }

    /// Typed text, or what a cell had when the file was written.
    fileprivate static func text(of xml: XMLElement?) -> String? {
        guard let xml else { return nil }
        let lines = xml.descendants("a:p").map { $0.descendants("a:t").map(\.text).joined() }
        let text = lines.isEmpty ? xml.descendants("c:v").first?.text ?? "" : lines.joined(separator: "\n")
        return text.isEmpty ? nil : text
    }
}

extension SheetChart.Series {
    fileprivate init?(_ xml: XMLElement) {
        guard let values = xml.at("c:val", "c:numRef", "c:f")?.text, !values.isEmpty else { return nil }
        let categories = xml.first("c:cat")?.elements.first?.first("c:f")?.text
        self.init(values: values, categories: categories, name: xml.at("c:tx", "c:strRef", "c:f")?.text)
        typedName = xml.at("c:tx", "c:v")?.text
        let shape = xml.first("c:spPr")
        let fill = shape?.first("a:solidFill") ?? shape?.at("a:ln", "a:solidFill")
        color = SheetColor(drawing: fill?.elements.first)
        // Every series gets the next color of the file by itself.
        let number = xml.first("c:idx")?.whole("val") ?? 0
        if color == .theme(4 + number % 6, tint: 0) { color = nil }
    }
}

extension SheetColor {
    private static let names: [String: Int] = [
        "bg1": 0, "lt1": 0, "tx1": 1, "dk1": 1, "bg2": 2, "lt2": 2, "tx2": 3, "dk2": 3, "accent1": 4, "accent2": 5,
        "accent3": 6, "accent4": 7, "accent5": 8, "accent6": 9,
    ]

    /// Drawings name colors in another way than cells.
    init?(drawing xml: XMLElement?) {
        guard let xml else { return nil }
        if let value = xml["val"], xml.name == "a:srgbClr", let number = UInt32(value, radix: 16) {
            self = .rgb(number)
            return
        }
        guard xml.name == "a:schemeClr", let number = xml["val"].flatMap({ Self.names[$0] }) else { return nil }
        // Files in the strict format write "50%".
        func share(_ name: String) -> Double? {
            guard let text = xml.first(name)?["val"] else { return nil }
            return text.hasSuffix("%") ? FileNumber.decimal(text.dropLast()).map { $0 / 100 }
                : FileNumber.decimal(text).map { $0 / 100_000 }
        }
        // Lighter: a smaller part of the color, and an offset. Darker: only a smaller part.
        let tint = share("a:lumOff") ?? share("a:lumMod").map { $0 - 1 } ?? 0
        self = .theme(number, tint: min(max(tint, -1), 1))
    }
}

// MARK: The numbers

/// What a chart shows at the moment.
public struct SheetChartData: Hashable, Sendable {
    public struct Series: Hashable, Sendable {
        public let name: String
        /// Red, green and blue.
        public let color: UInt32
        /// Nil: a gap.
        public let values: [Double?]
    }

    public let title: String?
    public let categories: [String]
    public let series: [Series]
    /// How the numbers beside the chart look.
    public let format: NumberFormat
    /// There were more numbers than a chart can show.
    public let isCut: Bool
}

extension Workbook {
    /// More points than this cannot be told apart on any screen.
    static let mostPoints = 2_000

    public func data(of chart: SheetChart, on id: Int) -> SheetChartData {
        let accents = Array(styles.palette.themeColors.dropFirst(4).prefix(6))
        var categories: [String] = [], series: [SheetChartData.Series] = [], isCut = false, format: NumberFormat?
        for (index, one) in chart.series.enumerated() {
            let (cells, wasCut) = self.cells(named: one.values, from: id, withHidden: chart.showsHiddenCells)
            isCut = isCut || wasCut
            format = format ?? cells.compactMap(\.self).first.map { styles[look: $0.look].format }
            if categories.isEmpty, let named = one.categories {
                categories = self.cells(named: named, from: id, withHidden: chart.showsHiddenCells).cells.map { cell in
                    cell.map(shown) ?? ""
                }
            }
            var name: String?
            if let place = one.name, let first = self.cells(named: place, from: id, withHidden: true).cells.first {
                name = first.map(shown)
            }
            let color = one.color.flatMap(styles.palette.rgb) ?? accents[index % max(accents.count, 1)]
            series.append(SheetChartData.Series(
                name: name ?? one.typedName ?? "Series \(index + 1)", color: color, values: cells.map { cell in
                    if case .number(let number) = cell?.value, number.isFinite { number } else { nil }
                }
            ))
        }
        let count = series.map(\.values.count).max() ?? 0
        categories += (categories.count..<max(count, categories.count)).map { "\($0 + 1)" }
        let title = chart.hidesTitle ? nil : chart.title ?? (series.count == 1 ? series.first?.name : nil)
        return SheetChartData(
            title: title, categories: Array(categories.prefix(count)), series: series,
            format: format ?? NumberFormat("General"), isCut: isCut
        )
    }

    /// The cells of an area, one after the other. Nil for a cell that is not there.
    func cells(named text: String, from id: Int, withHidden: Bool) -> (cells: [Cell?], isCut: Bool) {
        // Several areas are written in brackets.
        let areas = text.hasPrefix("(") ? String(text.dropFirst().dropLast()) : text
        var cells: [Cell?] = []
        for area in Self.areas(areas) {
            guard let reference = reference(area, from: id) else { continue }
            let sheet = reference.sheet, axis = sheet.columnAxis
            for row in reference.range.rows {
                if !withHidden, sheet.isHidden(row: row) { continue }
                let line = sheet.grid[row: row]
                for column in reference.range.columns where withHidden || axis.size(of: column) > 0 {
                    if cells.count == Self.mostPoints { return (cells, true) }
                    cells.append(line?[column])
                }
            }
        }
        return (cells, false)
    }

    /// Commas in the names of sheets do not count.
    private static func areas(_ text: String) -> [String] {
        var areas = [""], isQuoted = false
        for letter in text {
            if letter == "'" { isQuoted.toggle() }
            if letter == ",", !isQuoted { areas.append("") } else { areas[areas.count - 1].append(letter) }
        }
        return areas
    }

    private func reference(_ text: String, from id: Int) -> (sheet: Sheet, range: CellRange)? {
        if let reference = CellReference(text) {
            let sheet = reference.sheet.map { name in sheets.first { $0.name.isSheet(name) } } ?? sheet(id)
            return sheet.map { ($0, reference.range) }
        }
        // A name for cells, with the name of a sheet or of the file in front.
        let name = text.split(separator: "!").last.map(String.init) ?? text
        let known = names.first { $0.name.lowercased() == name.lowercased() }
        guard let known, let reference = CellReference(known.text), let owner = reference.sheet else { return nil }
        return sheets.first { $0.name.isSheet(owner) }.map { ($0, reference.range) }
    }
}
