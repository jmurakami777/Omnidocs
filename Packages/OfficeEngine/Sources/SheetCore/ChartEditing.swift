import Foundation
import FormulaCore
import OOXMLCore

extension Workbook {
    // MARK: New charts

    /// Finds out by itself where the names are, as Excel does.
    /// - Parameter range: one cell stands for everything around it.
    public func chart(_ kind: SheetChart.Kind, from range: CellRange, of id: Int) throws -> SheetChart {
        guard let sheet = sheet(id) else { throw SheetProblem.nothingToDraw }
        let wanted = range.count == 1 ? area(around: range.start, of: id) : range
        let extent = sheet.grid.extent
        guard extent.rows > 0, extent.columns > 0,
            let area = wanted.overlap(CellRange(rows: 0...extent.rows - 1, columns: 0...extent.columns - 1)) else {
            throw SheetProblem.nothingToDraw
        }
        let (rows, columns) = (area.rows, area.columns)
        func isName(_ row: Int, _ column: Int) -> Bool {
            guard let cell = sheet.grid[CellPosition(row: row, column: column)] else { return false }
            if case .text = cell.value { return true }
            return styles[look: cell.look].format.isTime
        }
        let hasCorner = rows.count > 1 && columns.count > 1
            && sheet.grid[area.start].map { $0.value.isEmpty } ?? true
        let hasTitles = rows.count > 1 && (hasCorner || columns.dropFirst(columns.count > 1 ? 1 : 0).contains {
            isName(rows.lowerBound, $0)
        })
        let hasNames = columns.count > 1 && (hasCorner || rows.dropFirst(hasTitles ? 1 : 0).contains {
            isName($0, columns.lowerBound)
        })
        let body = CellRange(
            rows: rows.lowerBound + (hasTitles ? 1 : 0)...rows.upperBound,
            columns: columns.lowerBound + (hasNames ? 1 : 0)...columns.upperBound
        )
        let names = Heads(
            column: hasNames ? columns.lowerBound : nil, row: hasTitles ? rows.lowerBound : nil, sheet: sheet.name
        )
        var series = names.series(in: body, isUpright: body.rows.count >= body.columns.count)
        series = series.filter { one in
            cells(named: one.values, from: id, withHidden: true).cells.contains {
                if case .number = $0?.value { true } else { false }
            }
        }
        guard !series.isEmpty else { throw SheetProblem.nothingToDraw }
        // A pie has room for one row of numbers.
        return SheetChart(kind: kind, series: kind == .pie ? Array(series.prefix(1)) : Array(series.prefix(255)))
    }

    /// Where the names stand beside and above the numbers.
    private struct Heads {
        let column: Int?
        let row: Int?
        let sheet: String

        func series(in body: CellRange, isUpright: Bool) -> [SheetChart.Series] {
            func text(_ rows: ClosedRange<Int>, _ columns: ClosedRange<Int>) -> String {
                CellReference(CellRange(rows: rows, columns: columns), sheet: sheet, isFixed: true).text
            }
            if isUpright {
                let categories = column.map { text(body.rows, $0...$0) }
                return body.columns.prefix(255).map { number in
                    let name = row.map { text($0...$0, number...number) }
                    return SheetChart.Series(
                        values: text(body.rows, number...number), categories: categories, name: name
                    )
                }
            }
            let categories = row.map { text($0...$0, body.columns) }
            return body.rows.prefix(255).map { number in
                let values = text(number...number, body.columns), name = column.map { text(number...number, $0...$0) }
                return SheetChart.Series(values: values, categories: categories, name: name)
            }
        }
    }

    /// - Returns: the number of the new object.
    @discardableResult
    public mutating func add(_ chart: SheetChart, to id: Int, at place: SheetObject.Place) throws -> Int {
        try demandUnprotected(id)
        guard case .to(let end) = place.size, let index = index(of: id) else { return 0 }
        let owner = ownPart(ofSheetAt: index)
        let known = try drawing(of: id)
        let part = known?.part ?? package.freeName("/xl/drawings/drawing", "xml")
        var root = known?.root ?? XMLElement("xdr:wsDr", ["xmlns:xdr": ChartXML.drawing, "xmlns:a": ChartXML.art])
        if known == nil {
            var links = try package.relationships(of: owner)
            let link = links.add("drawing", to: part)
            package.set(links, of: owner)
            if sheets[index].root["xmlns:r"] == nil { sheets[index].root["xmlns:r"] = Self.relationshipNamespace }
            sheets[index].set(XMLElement("drawing", ["r:id": link]))
        }
        let file = package.freeName("/xl/charts/chart", "xml")
        let xml = withNumbers(ChartXML.file(chart), on: id)
        package.set(xml, for: file, type: "application/vnd.openxmlformats-officedocument.drawingml.chart+xml")
        var links = try package.relationships(of: part)
        let link = links.add("chart", to: file)
        package.set(links, of: part)
        let number = FileNumber.next(
            after: root.descendants("xdr:cNvPr").compactMap { $0.whole("id") }, from: 2
        )
        root.children.append(.element(ChartXML.anchor(from: place.start, to: end, link: link, number: number)))
        package.set(root, for: part, type: "application/vnd.openxmlformats-officedocument.drawing+xml")
        return root.elements.count - 1
    }

    /// A new sheet gets its place in the file when something else has to refer to it.
    private mutating func ownPart(ofSheetAt index: Int) -> PartName {
        if let part = sheets[index].part { return part }
        let part = package.freeName("/xl/worksheets/sheet", "xml")
        package.set(XMLElement("worksheet", ["xmlns": Self.namespace]), for: part, type: Self.type + "worksheet+xml")
        sheets[index].part = part
        return part
    }

    // MARK: Changes

    /// Whatever else somebody has set in another program stays, as long as the kind of chart is the same.
    public mutating func change(chart object: Int, of id: Int, to new: SheetChart) throws {
        try demandUnprotected(id)
        guard let (drawing, root) = try drawing(of: id), root.elements.indices.contains(object),
            let link = root.elements[object].at("xdr:graphicFrame", "a:graphic", "a:graphicData", "c:chart")?["r:id"],
            let part = try package.relationships(of: drawing)[link]?.part, let xml = try package.xml(of: part),
            let old = SheetChart(xml), var chart = xml.first("c:chart") else { return }
        if (old.kind, old.grouping, old.isRing, old.series) != (new.kind, new.grouping, new.isRing, new.series) {
            chart = chart.setting(ChartXML.plotArea(new), order: ChartXML.order)
        }
        if (old.title, old.hidesTitle, old.series.count) != (new.title, new.hidesTitle, new.series.count) {
            chart = ChartXML.withTitle(chart, of: new)
        }
        if old.showsLegend != new.showsLegend {
            chart = new.showsLegend ? chart.setting(ChartXML.legend, order: ChartXML.order)
                : chart.removing("c:legend")
        }
        package.set(withNumbers(xml.setting(chart), on: id), for: part)
    }

    // MARK: Numbers in the file

    /// Programs that do not calculate, such as a preview, show the numbers that a chart had last.
    func refreshCharts(in package: inout OfficePackage) throws {
        for sheet in sheets {
            guard let owner = sheet.part else { continue }
            for drawing in try package.relationships(of: owner).all("drawing").compactMap(\.part) {
                for part in try package.relationships(of: drawing).all("chart").compactMap(\.part) {
                    guard let old = try package.xml(of: part) else { continue }
                    let new = withNumbers(old, on: sheet.id)
                    if new != old { package.set(new, for: part) }
                }
            }
        }
    }

    private func withNumbers(_ xml: XMLElement, on id: Int) -> XMLElement {
        let withHidden = xml.at("c:chart", "c:plotVisOnly")?["val"] == "0"
        return withNumbers(in: xml, on: id, withHidden: withHidden)
    }

    private func withNumbers(in xml: XMLElement, on id: Int, withHidden: Bool) -> XMLElement {
        if ["c:strRef", "c:numRef"].contains(xml.name) { return withNumbers(of: xml, on: id, withHidden: withHidden) }
        var new = xml
        new.children = xml.children.map { child in
            guard case .element(let element) = child else { return child }
            return .element(withNumbers(in: element, on: id, withHidden: withHidden))
        }
        return new
    }

    private func withNumbers(of reference: XMLElement, on id: Int, withHidden: Bool) -> XMLElement {
        guard let text = reference.first("c:f")?.text else { return reference }
        let cells = cells(named: text, from: id, withHidden: withHidden).cells
        guard !cells.isEmpty else { return reference }
        let isNumbers = reference.name == "c:numRef", name = isNumbers ? "c:numCache" : "c:strCache"
        let old = reference.first(name)
        var points: [XMLNode] = []
        for (index, cell) in cells.enumerated() {
            guard let cell, !cell.value.isEmpty else { continue }
            let value: String
            if isNumbers {
                guard case .number(let number) = cell.value else { continue }
                value = "\(number)"
            } else {
                value = shown(cell)
            }
            let text = XMLElement("c:v", [], [.text(value)])
            points.append(.element(XMLElement("c:pt", ["idx": "\(index)"], [text])))
        }
        if let old, Self.isSame(old, points, count: cells.count, isNumbers: isNumbers) { return reference }
        var children: [XMLNode] = []
        if isNumbers {
            let first = cells.compactMap(\.self).first
            let code = old?.first("c:formatCode")?.text ?? first.map { styles[look: $0.look].format.code } ?? "General"
            children.append(.element(XMLElement("c:formatCode", [], [.text(code)])))
        }
        children.append(.element(XMLElement("c:ptCount", ["val": "\(cells.count)"])))
        return reference.setting(XMLElement(name, [], children + points), order: ["c:f", name, "c:extLst"])
    }

    /// Excel writes some numbers with other digits. That is no reason to touch the file.
    private static func isSame(_ old: XMLElement, _ points: [XMLNode], count: Int, isNumbers: Bool) -> Bool {
        let before = old.all("c:pt")
        guard old.first("c:ptCount")?["val"] == "\(count)", before.count == points.count else { return false }
        return zip(before, points).allSatisfy { left, right in
            guard case .element(let right) = right, left["idx"] == right["idx"] else { return false }
            let one = left.first("c:v")?.text ?? "", two = right.first("c:v")?.text ?? ""
            return one == two || isNumbers && Double(one) != nil && Double(one) == Double(two)
        }
    }
}
