import Charts
import SheetCore
import SwiftUI

/// A chart of a workbook, on white like the cells around it.
struct SheetChartView: View {
    /// One bar, one point or one slice.
    private struct Point: Identifiable {
        let id: Int
        let series: String
        let place: Int
        let value: Double
        let color: Color
    }

    let chart: SheetChart
    let data: SheetChartData
    let zoom: Double

    var body: some View {
        VStack(spacing: 6 * zoom) {
            if let title = data.title {
                Text(title).font(.system(size: 14 * zoom, weight: .medium)).lineLimit(2)
            }
            plot.frame(maxWidth: .infinity, maxHeight: .infinity)
            if chart.showsLegend, !legend.isEmpty { legendView }
        }
        .padding(8 * zoom)
        .foregroundStyle(Self.gray)
        .background(.white)
        .overlay { Rectangle().stroke(Color(UIColor(rgb: 0xD9DCD8)), lineWidth: 1) }
        .environment(\.colorScheme, .light)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(data.title ?? "Chart")
    }

    private static let gray = Color(UIColor(rgb: 0x404744))
    /// The colors of slices, because all slices belong to one row of numbers.
    private static let sliceColors: [UInt32] = [
        0x4472C4, 0xED7D31, 0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x264478, 0x9E480E, 0x636363, 0x997300,
    ]

    private static func color(_ number: UInt32) -> Color { Color(UIColor(rgb: number)) }

    @ViewBuilder private var plot: some View {
        switch chart.kind {
        case .columns: columns
        case .bars: bars
        case .line: line
        case .pie: pie
        }
    }

    private var points: [Point] {
        var points: [Point] = []
        for (number, series) in data.series.enumerated() {
            for (place, value) in series.values.enumerated() {
                guard let value else { continue }
                points.append(Point(
                    id: points.count, series: "\(number)", place: place, value: value, color: Self.color(series.color)
                ))
            }
        }
        return points
    }

    private var stacking: MarkStackingMethod { chart.grouping == .percentStacked ? .normalized : .standard }
    private var isBeside: Bool { chart.grouping == .clustered && data.series.count > 1 }

    // MARK: Kinds

    private var columns: some View {
        Chart(points) { point in
            if isBeside {
                BarMark(x: .value("Name", name(point.place)), y: .value("Value", point.value))
                    .position(by: .value("Row", point.series))
                    .foregroundStyle(point.color)
            } else {
                BarMark(x: .value("Name", name(point.place)), y: .value("Value", point.value), stacking: stacking)
                    .foregroundStyle(point.color)
            }
        }
        .chartXScale(domain: names)
        .chartXAxis { nameAxis(.bottom) }
        .chartYAxis { valueAxis(.leading) }
    }

    private var bars: some View {
        Chart(points) { point in
            if isBeside {
                BarMark(x: .value("Value", point.value), y: .value("Name", name(point.place)))
                    .position(by: .value("Row", point.series))
                    .foregroundStyle(point.color)
            } else {
                BarMark(x: .value("Value", point.value), y: .value("Name", name(point.place)), stacking: stacking)
                    .foregroundStyle(point.color)
            }
        }
        // Excel begins at the bottom.
        .chartYScale(domain: Array(names.reversed()))
        .chartYAxis { nameAxis(.leading) }
        .chartXAxis { valueAxis(.bottom) }
    }

    private var line: some View {
        Chart(points) { point in
            LineMark(
                x: .value("Name", name(point.place)), y: .value("Value", point.value),
                series: .value("Row", point.series)
            )
            .foregroundStyle(point.color)
            .lineStyle(StrokeStyle(lineWidth: 2 * zoom, lineCap: .round, lineJoin: .round))
        }
        .chartXScale(domain: names)
        .chartXAxis { nameAxis(.bottom) }
        .chartYAxis { valueAxis(.leading) }
    }

    private var pie: some View {
        Chart(points) { point in
            SectorMark(
                angle: .value("Value", max(point.value, 0)), innerRadius: .ratio(chart.isRing ? 0.55 : 0),
                angularInset: 0.75
            )
            .foregroundStyle(Self.slice(point.place))
        }
    }

    private static func slice(_ place: Int) -> Color { color(sliceColors[place % sliceColors.count]) }

    // MARK: Axes

    /// Two places can have the same name, so each has its number in front, which nobody sees.
    private func name(_ place: Int) -> String { "\(place)\u{1F}" + (data.categories[safe: place] ?? "") }
    private var names: [String] { data.categories.indices.map(name) }

    /// Only so many names that they do not cover each other.
    private var shownNames: [String] {
        let step = max(1, Int((Double(names.count) / 12).rounded(.up)))
        return stride(from: 0, to: names.count, by: step).map { names[$0] }
    }

    /// Where Excel has them. Without a place, iOS puts them on the right.
    private func nameAxis(_ side: AxisMarkPosition) -> some AxisContent {
        AxisMarks(position: side, values: shownNames) { value in
            AxisValueLabel {
                let text = value.as(String.self)?.split(separator: "\u{1F}", omittingEmptySubsequences: false).last
                Text(text.map(String.init) ?? "").font(.system(size: 10 * zoom)).lineLimit(2)
            }
        }
    }

    private func valueAxis(_ side: AxisMarkPosition) -> some AxisContent {
        AxisMarks(position: side) { value in
            AxisGridLine().foregroundStyle(Color(UIColor(rgb: 0xE3E5E1)))
            AxisValueLabel { Text(text(of: value.as(Double.self))).font(.system(size: 10 * zoom)) }
        }
    }

    private func text(of number: Double?) -> String {
        guard let number else { return "" }
        if chart.grouping == .percentStacked { return number.formatted(.percent.precision(.fractionLength(0))) }
        return data.format.text(.number(number)) ?? ""
    }

    // MARK: Legend

    private var legend: [(id: Int, name: String, color: Color)] {
        guard chart.kind == .pie else {
            return data.series.enumerated().map { ($0.offset, $0.element.name, Self.color($0.element.color)) }
        }
        return data.categories.enumerated().map { ($0.offset, $0.element, Self.slice($0.offset)) }
    }

    private var legendView: some View {
        // Too many names would leave no room for the chart.
        HStack(spacing: 12 * zoom) {
            ForEach(legend.prefix(6), id: \.id) { entry in
                HStack(spacing: 4 * zoom) {
                    RoundedRectangle(cornerRadius: 2).fill(entry.color).frame(width: 9 * zoom, height: 9 * zoom)
                    Text(entry.name).font(.system(size: 10 * zoom)).lineLimit(1)
                }
            }
            if legend.count > 6 { Text("…").font(.system(size: 10 * zoom)) }
        }
    }
}
