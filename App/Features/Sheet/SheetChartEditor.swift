import SheetCore
import SwiftUI

/// The kind, the title and the look of a chart.
struct SheetChartEditor: View {
    @State private var chart: SheetChart?
    @State private var title = ""
    let model: SheetModel
    let id: Int

    var body: some View {
        SheetWindow(title: "Chart", button: "Save", finish: save) {
            Form {
                if let chart = Binding($chart) {
                    preview(chart.wrappedValue)
                    kind(chart)
                    Section {
                        TextField("Title", text: $title).accessibilityIdentifier("chart title")
                        Toggle("Show the names of the colours", isOn: chart.showsLegend)
                    }
                }
            }
        }
        .onAppear {
            guard chart == nil, let old = model.chart(id) else { return }
            chart = old
            title = old.hidesTitle ? "" : model.shown?.charts[id]?.title ?? ""
        }
    }

    @ViewBuilder private func preview(_ chart: SheetChart) -> some View {
        if let shown = model.shown {
            let chart = titled(chart)
            Section {
                SheetChartView(chart: chart, data: shown.book.data(of: chart, on: shown.sheet.id), zoom: 1)
                    .frame(height: 200)
                    .listRowInsets(EdgeInsets())
            }
        }
    }

    private func kind(_ chart: Binding<SheetChart>) -> some View {
        Section {
            Picker("Kind", selection: chart.kind) {
                ForEach(SheetChart.Kind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            if chart.wrappedValue.kind == .pie {
                Toggle("With a hole", isOn: chart.isRing)
            } else if chart.wrappedValue.kind != .line, chart.wrappedValue.series.count > 1 {
                Picker("Several rows of numbers", selection: chart.grouping) {
                    Text("Side by side").tag(SheetChart.Grouping.clustered)
                    Text("On top of each other").tag(SheetChart.Grouping.stacked)
                    Text("As parts of 100 %").tag(SheetChart.Grouping.percentStacked)
                }
            }
        }
    }

    private func titled(_ chart: SheetChart) -> SheetChart {
        var chart = chart
        let text = title.trimmingCharacters(in: .whitespaces)
        chart.hidesTitle = text.isEmpty
        // The name of the only row of numbers changes with its cell.
        if text != model.shown?.charts[id]?.title || chart.title != nil { chart.title = text.isEmpty ? nil : text }
        return chart
    }

    private func save() {
        guard let chart else { return }
        let new = titled(chart)
        if new != model.chart(id) { Task { await model.changeChart(id, to: new) } }
    }
}
