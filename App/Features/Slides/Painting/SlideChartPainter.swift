import SlideCore
import UIKit

/// Paints a chart from its saved numbers. Simple, but with the right colors and proportions.
struct SlideChartPainter {
    let chart: SlideChart
    let size: CGSize

    private static let ink = SlideColor(0x404744)
    private static let grid = UIColor(white: 0.85, alpha: 1).cgColor

    private var letters: Double { min(max(size.height / 24, 7), 14) }

    func paint(in context: CGContext) {
        guard size.width > 20, size.height > 20 else { return }
        var area = CGRect(origin: .zero, size: size).insetBy(dx: letters * 0.6, dy: letters * 0.6)
        if let title = chart.title {
            let high = letters * 1.4 * 1.8
            write(title, CGRect(x: area.minX, y: area.minY, width: area.width, height: high), 1.4, in: context)
            area = CGRect(x: area.minX, y: area.minY + high, width: area.width, height: area.height - high)
        }
        if chart.hasLegend {
            let high = letters * 2
            paintLegend(CGRect(x: area.minX, y: area.maxY - high, width: area.width, height: high), in: context)
            area.size.height -= high
        }
        guard area.height > 10 else { return }
        if chart.kind == .pie { paintPie(area, in: context) } else { paintPlot(area, in: context) }
    }

    // MARK: Words

    private func write(
        _ words: String, _ area: CGRect, _ scale: Double = 1, _ side: SlideParagraph.Alignment = .center,
        in context: CGContext
    ) {
        var look = SlideRunLook()
        look.size = letters * scale
        look.color = Self.ink
        var paragraph = SlideParagraph(), text = SlideText()
        paragraph.runs = [SlideRun(text: words, look: look)]
        paragraph.alignment = side
        text.paragraphs = [paragraph]
        let layout = SlideTextLayout(text, width: area.width)
        guard let line = layout.lines.first else { return }
        // Only as many letters as there is room for.
        context.saveGState()
        context.clip(to: area)
        let high = layout.lines.count > 1 ? line.baseline * 1.2 : layout.height
        let start = CGPoint(x: area.minX, y: area.midY - high / 2)
        layout.draw(in: context, at: start)
        context.restoreGState()
    }

    private func width(of words: String) -> Double {
        Double((words as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: letters)]).width)
    }

    private func paintLegend(_ area: CGRect, in context: CGContext) {
        var names: [(name: String, color: SlideColor)] = chart.series.map { ($0.name, $0.color) }
        if chart.kind == .pie {
            names = chart.sliceColors.enumerated().map { index, color in
                (chart.categories.indices.contains(index) ? chart.categories[index] : "\(index + 1)", color)
            }
        }
        let widths = names.map { width(of: $0.name) + letters * 2.2 }, all = widths.reduce(0, +)
        // What has no room is made narrower.
        let scale = min(1, area.width / max(all, 1))
        var x = area.midX - all * scale / 2
        for (entry, width) in zip(names, widths) {
            let sign = CGRect(x: x, y: area.midY - letters * 0.35, width: letters * 0.7, height: letters * 0.7)
            context.setFillColor(UIColor(entry.color).cgColor)
            context.fill(sign)
            let room = CGRect(
                x: sign.maxX + letters * 0.3, y: area.minY, width: max(width * scale - letters, 1), height: area.height
            )
            write(entry.name, room, 1, .left, in: context)
            x += width * scale
        }
    }

    // MARK: Pie

    private func paintPie(_ area: CGRect, in context: CGContext) {
        let values = (chart.series.first?.values ?? []).map { max($0 ?? 0, 0) }, all = values.reduce(0, +)
        guard all > 0 else { return }
        let center = CGPoint(x: area.midX, y: area.midY), radius = min(area.width, area.height) / 2 * 0.94
        // It begins above and goes clockwise.
        var angle = -Double.pi / 2
        for (index, value) in values.enumerated() where value > 0 {
            let end = angle + value / all * 2 * .pi
            let slice = CGMutablePath(), hole = radius * CGFloat(chart.hole)
            let across: CGFloat = cos(CGFloat(angle)), down: CGFloat = sin(CGFloat(angle))
            slice.move(to: CGPoint(x: center.x + across * hole, y: center.y + down * hole))
            slice.addArc(center: center, radius: radius, startAngle: angle, endAngle: end, clockwise: false)
            slice.addArc(
                center: center, radius: radius * chart.hole, startAngle: end, endAngle: angle, clockwise: true
            )
            slice.closeSubpath()
            context.addPath(slice)
            context.setFillColor(UIColor(chart.sliceColors[index % chart.sliceColors.count]).cgColor)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(1)
            context.drawPath(using: .fillStroke)
            angle = end
        }
    }

    // MARK: Columns, bars, lines

    private func paintPlot(_ area: CGRect, in context: CGContext) {
        let steps = chart.steps, isLying = chart.kind == .bars
        guard let low = steps.first, let high = steps.last, high > low, chart.count > 0 else { return }
        let names = steps.map { number in
            chart.grouping == .shares ? number.formatted(.percent.precision(.fractionLength(0)))
                : number.formatted(.number.precision(.significantDigits(1...6)))
        }
        let line = letters * 1.6
        let beside = isLying ? min((chart.categories.map(width).max() ?? 0) + letters, area.width * 0.35)
            : (names.map(width).max() ?? 0) + letters * 0.6
        let plot = CGRect(
            x: area.minX + beside, y: area.minY + line / 2, width: area.width - beside - letters,
            height: area.height - line * 1.5
        )
        guard plot.width > 5, plot.height > 5 else { return }
        let scale = Scale(low: low, high: high, plot: plot, isLying: isLying, count: chart.count)
        context.setLineWidth(0.5)
        for (step, name) in zip(steps, names) {
            let place = scale.place(step)
            context.setStrokeColor(Self.grid)
            if isLying {
                context.strokeLineSegments(between: [CGPoint(x: place, y: plot.minY), CGPoint(x: place, y: plot.maxY)])
                write(name, CGRect(x: place - 40, y: plot.maxY, width: 80, height: line), in: context)
            } else {
                context.strokeLineSegments(between: [CGPoint(x: plot.minX, y: place), CGPoint(x: plot.maxX, y: place)])
                let room = CGRect(x: area.minX, y: place - line / 2, width: beside - letters * 0.4, height: line)
                write(name, room, 1, .right, in: context)
            }
        }
        paintNames(scale, area, beside, line, in: context)
        switch chart.kind {
        case .columns, .bars: paintBars(scale, in: context)
        default: paintLines(scale, in: context)
        }
    }

    private func paintNames(
        _ scale: Scale, _ area: CGRect, _ beside: Double, _ line: Double, in context: CGContext
    ) {
        let isLying = scale.isLying, plot = scale.plot
        // When there are too many, only some are shown.
        let room = isLying ? scale.unit / line : scale.unit / max((chart.categories.map(width).max() ?? 1) * 0.7, 1)
        let every = max(Int((1 / max(room, 0.01)).rounded(.up)), 1)
        for (index, name) in chart.categories.enumerated() where index % every == 0 {
            let middle = scale.middle(index)
            write(name, isLying
                ? CGRect(x: area.minX, y: middle - line / 2, width: beside - letters * 0.4, height: line)
                : CGRect(
                    x: middle - scale.unit * Double(every) / 2, y: plot.maxY, width: scale.unit * Double(every),
                    height: line
                ), 1, isLying ? .right : .center, in: context)
        }
    }

    /// Turns numbers into places.
    private struct Scale {
        let low, high: Double
        let plot: CGRect
        let isLying: Bool
        let count: Int

        /// The room for one name.
        var unit: Double { (isLying ? plot.height : plot.width) / Double(count) }

        func place(_ value: Double) -> Double {
            let share = (value - low) / (high - low)
            return isLying ? plot.minX + share * plot.width : plot.maxY - share * plot.height
        }

        /// PowerPoint begins below when bars lie.
        func middle(_ index: Int) -> Double {
            isLying ? plot.maxY - (Double(index) + 0.5) * unit : plot.minX + (Double(index) + 0.5) * unit
        }
    }

    /// Where the value of one row begins and ends at each name.
    private func spans() -> [[(from: Double, to: Double)?]] {
        var up = [Double](repeating: 0, count: chart.count), down = up
        let sums = (0..<chart.count).map { place in
            chart.series.reduce(0.0) { $0 + abs(value(of: $1, place) ?? 0) }
        }
        return chart.series.map { series in
            (0..<chart.count).map { place -> (from: Double, to: Double)? in
                guard var value = value(of: series, place) else { return nil }
                if chart.grouping == .beside { return (0, value) }
                if chart.grouping == .shares { value = sums[place] > 0 ? value / sums[place] : 0 }
                let from = value < 0 ? down[place] : up[place]
                if value < 0 { down[place] += value } else { up[place] += value }
                return (from, from + value)
            }
        }
    }

    private func value(of series: SlideChart.Series, _ place: Int) -> Double? {
        series.values.indices.contains(place) ? series.values[place] : nil
    }

    private func paintBars(_ scale: Scale, in context: CGContext) {
        let isBeside = chart.grouping == .beside, number = isBeside ? chart.series.count : 1
        let wide = scale.unit * 0.7 / Double(number)
        for (row, spans) in spans().enumerated() {
            context.setFillColor(UIColor(chart.series[row].color).cgColor)
            for (place, span) in spans.enumerated() {
                guard let span else { continue }
                let (from, to) = (scale.place(span.from), scale.place(span.to))
                let step = Double(isBeside ? row : 0) * wide - scale.unit * 0.35
                // The first row is the lowest one when bars lie.
                let start = scale.isLying ? scale.middle(place) - step - wide : scale.middle(place) + step
                context.fill(scale.isLying
                    ? CGRect(x: min(from, to), y: start, width: abs(to - from), height: wide)
                    : CGRect(x: start, y: min(from, to), width: wide, height: abs(to - from)))
            }
        }
    }

    private func paintLines(_ scale: Scale, in context: CGContext) {
        for (row, spans) in spans().enumerated() {
            let color = UIColor(chart.series[row].color)
            let points = spans.enumerated().map { place, span in
                span.map { (x: scale.middle(place), from: scale.place($0.from), to: scale.place($0.to)) }
            }
            for part in points.split(whereSeparator: { $0 == nil }) {
                let known = part.compactMap(\.self)
                let line = known.map { CGPoint(x: $0.x, y: $0.to) }
                if chart.kind == .area {
                    context.addLines(between: line + known.reversed().map { CGPoint(x: $0.x, y: $0.from) })
                    context.closePath()
                    context.setFillColor(color.withAlphaComponent(0.8).cgColor)
                    context.fillPath()
                } else {
                    context.setStrokeColor(color.cgColor)
                    context.setLineWidth(2)
                    context.setLineJoin(.round)
                    context.addLines(between: line)
                    context.strokePath()
                }
            }
        }
    }
}
