import OOXMLCore

/// A chart with the numbers that PowerPoint has saved in it.
public struct SlideChart: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case columns, bars, line, area, pie }
    /// How several rows of numbers stand together.
    public enum Grouping: Hashable, Sendable { case beside, stacked, shares }

    public struct Series: Hashable, Sendable {
        public let name: String
        public let color: SlideColor
        /// Nil: a gap.
        public let values: [Double?]
    }

    public let kind: Kind
    public let grouping: Grouping
    public let title: String?
    public let categories: [String]
    public let series: [Series]
    /// Of the slices of a pie.
    public let sliceColors: [SlideColor]
    public let hasLegend: Bool
    /// The empty middle of a ring, as a part of its size.
    public let hole: Double

    /// More points cannot be told apart.
    private static let mostPoints = 2_000
    private static let kinds: [String: Kind] = [
        "c:barChart": .columns, "c:bar3DChart": .columns, "c:lineChart": .line, "c:line3DChart": .line,
        "c:areaChart": .area, "c:area3DChart": .area, "c:pieChart": .pie, "c:pie3DChart": .pie,
        "c:doughnutChart": .pie,
    ]

    /// Nil when it is of a kind that the app cannot draw, or consists of several kinds.
    init?(_ xml: XMLElement, _ look: LookReader) {
        guard let chart = xml.first("c:chart"), let area = chart.first("c:plotArea") else { return nil }
        let plots = area.elements.filter { $0.name.hasSuffix("Chart") }
        guard plots.count == 1, let plot = plots.first, var kind = Self.kinds[plot.name] else { return nil }
        if kind == .columns, plot.first("c:barDir")?["val"] == "bar" { kind = .bars }
        let all = plot.all("c:ser")
        guard !all.isEmpty else { return nil }
        self.kind = kind
        grouping = switch plot.first("c:grouping")?["val"] {
        case "stacked": .stacked
        case "percentStacked": .shares
        default: .beside
        }
        let accents = (1...6).map { look.colors.named("accent\($0)") ?? .black }
        series = all.enumerated().map { index, one in
            Series(
                name: Self.texts(one.first("c:tx")).first ?? "",
                color: Self.color(one, look) ?? accents[index % accents.count], values: Self.numbers(one.first("c:val"))
            )
        }
        categories = Self.texts(all[0].first("c:cat"))
        var slices = (0..<max(series[0].values.count, 1)).map { accents[$0 % accents.count] }
        for point in all[0].all("c:dPt") {
            guard let index = point.first("c:idx")?["val"].flatMap({ Int($0) }), slices.indices.contains(index),
                let color = Self.color(point, look) else { continue }
            slices[index] = color
        }
        sliceColors = slices
        hasLegend = chart.first("c:legend") != nil
        let size = plot.first("c:holeSize")?["val"].flatMap { Double($0.replacing("%", with: "")) }
        hole = size.map { min(max($0, 0), 90) / 100 } ?? 0
        let words = chart.first("c:title")?.descendants("a:t").map(\.text).joined() ?? ""
        let usual = chart.first("c:title") != nil && all.count == 1 ? series[0].name : ""
        title = words.isEmpty ? (usual.isEmpty ? nil : usual) : words
    }

    private static func color(_ xml: XMLElement, _ look: LookReader) -> SlideColor? {
        guard let shape = xml.first("c:spPr") else { return nil }
        // The color of a line is in its own element.
        if let line = xml.name == "c:ser" ? look.line(shape.first("a:ln")) : nil, look.fill(in: shape) == nil {
            return line.color
        }
        switch look.fill(in: shape) {
        case .color(let color): return color
        case .gradient(let gradient): return gradient.stops.first?.color
        default: return nil
        }
    }

    private static func points(_ xml: XMLElement?) -> [Int: String] {
        guard let holder = xml?.elements.first else { return [:] }
        let caches = ["c:numCache", "c:strCache", "c:multiLvlStrCache"]
        let cache = caches.lazy.compactMap { holder.first($0) }.first ?? holder
        // Of several levels of names, the first one is the nearest to the chart.
        let level = cache.first("c:lvl") ?? cache
        var found: [Int: String] = [:]
        for point in level.all("c:pt").prefix(mostPoints) {
            guard let index = point["idx"].flatMap({ Int($0) }), (0..<mostPoints).contains(index) else { continue }
            found[index] = point.first("c:v")?.text
        }
        if holder.name == "c:v" { found[0] = holder.text }
        return found
    }

    private static func texts(_ xml: XMLElement?) -> [String] {
        let points = points(xml)
        guard let last = points.keys.max() else { return [] }
        return (0...last).map { points[$0] ?? "" }
    }

    private static func numbers(_ xml: XMLElement?) -> [Double?] {
        let points = points(xml)
        guard let last = points.keys.max() else { return [] }
        return (0...last).map { index -> Double? in
            guard let number = points[index].flatMap({ Double($0) }), number.isFinite else { return nil }
            return number
        }
    }

    // MARK: The numbers beside it

    /// From the lowest to the highest value that has to be seen. 0 is always there.
    public var range: ClosedRange<Double> {
        if grouping == .shares { return 0...1 }
        var low = 0.0, high = 0.0
        for place in 0..<count {
            let values = series.compactMap { $0.values.indices.contains(place) ? $0.values[place] : nil }
            if grouping == .stacked {
                high = max(high, values.filter { $0 > 0 }.reduce(0, +))
                low = min(low, values.filter { $0 < 0 }.reduce(0, +))
            } else {
                high = max(high, values.max() ?? 0)
                low = min(low, values.min() ?? 0)
            }
        }
        return low...(high > low ? high : low + 1)
    }

    public var count: Int { max(series.map(\.values.count).max() ?? 0, categories.count) }

    /// Round numbers that include the whole range: 1, 2 or 5 with zeros.
    public var steps: [Double] {
        let range = range, wanted = (range.upperBound - range.lowerBound) / 5
        guard wanted > 0, wanted.isFinite else { return [0, 1] }
        let unit = pow10(wanted), share = wanted / unit
        let step = unit * (share <= 1 ? 1 : share <= 2 ? 2 : share <= 5 ? 5 : 10)
        let first = (range.lowerBound / step + 1e-9).rounded(.down)
        let last = (range.upperBound / step - 1e-9).rounded(.up)
        guard last - first < 50 else { return [range.lowerBound, range.upperBound] }
        return stride(from: first, through: last, by: 1).map { $0 * step }
    }

    /// The next smaller number of the form 1, 10, 100.
    private func pow10(_ number: Double) -> Double {
        var unit = 1.0
        while unit > number { unit /= 10 }
        while unit * 10 <= number { unit *= 10 }
        return unit
    }
}

extension Deck {
    /// Nil when the app can only tell that there is a chart.
    public func chart(_ part: PartName, on slide: Int) -> SlideChart? {
        guard let index = index(of: slide), let xml = chartXML(part) else { return nil }
        return SlideChart(xml, context(of: slides[index]).reader)
    }
}
