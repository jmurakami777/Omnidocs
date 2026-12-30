import Foundation
import OOXMLCore

/// How a chart is written.
enum ChartXML {
    static let drawing = "http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing"
    static let art = "http://schemas.openxmlformats.org/drawingml/2006/main"
    private static let chart = "http://schemas.openxmlformats.org/drawingml/2006/chart"
    static let order = [
        "c:title", "c:autoTitleDeleted", "c:pivotFmts", "c:view3D", "c:floor", "c:sideWall", "c:backWall", "c:plotArea",
        "c:legend", "c:plotVisOnly", "c:dispBlanksAs", "c:showDLblsOverMax", "c:extLst",
    ]
    private static let categoryAxis = "500000001", valueAxis = "500000002"

    private static func value(_ name: String, _ value: String) -> XMLElement { XMLElement(name, ["val": value]) }
    private static func text(_ name: String, _ text: String) -> XMLElement { XMLElement(name, [], [.text(text)]) }

    static func file(_ new: SheetChart) -> XMLElement {
        var content = XMLElement("c:chart", [:], [
            plotArea(new), value("c:plotVisOnly", "1"), value("c:dispBlanksAs", "gap"),
        ])
        content = withTitle(content, of: new)
        if new.showsLegend { content = content.setting(legend, order: order) }
        return XMLElement("c:chartSpace", [
            "xmlns:c": chart, "xmlns:a": art, "xmlns:r": Workbook.relationshipNamespace,
        ], [value("c:roundedCorners", "0"), content])
    }

    static func anchor(
        from start: SheetObject.Place.Corner, to end: SheetObject.Place.Corner, link: String, number: Int
    ) -> XMLElement {
        let names = XMLElement("xdr:nvGraphicFramePr", [:], [
            XMLElement("xdr:cNvPr", ["id": "\(number)", "name": "Chart \(number)"]),
            XMLElement("xdr:cNvGraphicFramePr"),
        ])
        let form = XMLElement("xdr:xfrm", [:], [
            XMLElement("a:off", ["x": "0", "y": "0"]), XMLElement("a:ext", ["cx": "0", "cy": "0"]),
        ])
        let reference = XMLElement("c:chart", [
            "xmlns:c": chart, "xmlns:r": Workbook.relationshipNamespace, "r:id": link,
        ])
        let graphic = XMLElement("a:graphic", [:], [XMLElement("a:graphicData", ["uri": chart], [reference])])
        return XMLElement("xdr:twoCellAnchor", ["editAs": "oneCell"], [
            SheetObject.xml("xdr:from", start), SheetObject.xml("xdr:to", end),
            XMLElement("xdr:graphicFrame", ["macro": ""], [names, form, graphic]), XMLElement("xdr:clientData"),
        ])
    }

    // MARK: Title and legend

    static let legend = XMLElement("c:legend", [:], [value("c:legendPos", "b"), value("c:overlay", "0")])

    static func withTitle(_ chart: XMLElement, of new: SheetChart) -> XMLElement {
        let isHidden = new.hidesTitle || new.title == nil && new.series.count != 1
        let chart = chart.setting(value("c:autoTitleDeleted", isHidden ? "1" : "0"), order: order)
        guard !isHidden else { return chart.removing("c:title") }
        // Without words of its own, the title is the name of the only series.
        var title = XMLElement("c:title", [:], [value("c:overlay", "0")])
        if let words = new.title {
            let lines = words.split(separator: "\n", omittingEmptySubsequences: false).map { line in
                XMLElement("a:p", [:], [XMLElement("a:r", [:], [text("a:t", String(line))])])
            }
            let rich = XMLElement("c:rich", [:], [XMLElement("a:bodyPr")] + lines)
            title.children.insert(.element(XMLElement("c:tx", [:], [rich])), at: 0)
        }
        return chart.setting(title, order: order)
    }

    // MARK: The plot

    static func plotArea(_ new: SheetChart) -> XMLElement {
        let series = new.series.enumerated().map { ChartXML.series($1, number: $0, kind: new.kind) }
        let axes = [value("c:axId", categoryAxis), value("c:axId", valueAxis)]
        let grouping = new.kind == .line && new.grouping == .clustered ? "standard" : new.grouping.rawValue
        let plot: XMLElement
        switch new.kind {
        case .columns, .bars:
            let start = [
                value("c:barDir", new.kind == .bars ? "bar" : "col"), value("c:grouping", grouping),
                value("c:varyColors", "0"),
            ]
            var end = [value("c:gapWidth", new.grouping == .clustered ? "80" : "50")]
            if new.grouping != .clustered { end.append(value("c:overlap", "100")) }
            plot = XMLElement("c:barChart", [:], start + series + end + axes)
        case .line:
            let start = [value("c:grouping", grouping), value("c:varyColors", "0")]
            plot = XMLElement("c:lineChart", [:], start + series + [value("c:marker", "1")] + axes)
        case .pie:
            var end = [value("c:firstSliceAng", "0")]
            if new.isRing { end.append(value("c:holeSize", "50")) }
            let name = new.isRing ? "c:doughnutChart" : "c:pieChart"
            return XMLElement("c:plotArea", [:], [
                XMLElement("c:layout"), XMLElement(name, [:], [value("c:varyColors", "1")] + series + end),
            ])
        }
        return XMLElement("c:plotArea", [:], [XMLElement("c:layout"), plot] + ChartXML.axes(isLying: new.kind == .bars))
    }

    private static func axes(isLying: Bool) -> [XMLElement] {
        func start(_ name: String, _ place: String) -> [XMLElement] {
            [
                value("c:axId", name), XMLElement("c:scaling", [:], [value("c:orientation", "minMax")]),
                value("c:delete", "0"), value("c:axPos", place),
            ]
        }
        func end(_ other: String) -> [XMLElement] {
            [
                value("c:majorTickMark", "none"), value("c:minorTickMark", "none"), value("c:tickLblPos", "nextTo"),
                value("c:crossAx", other), value("c:crosses", "autoZero"),
            ]
        }
        let format = XMLElement("c:numFmt", ["formatCode": "General", "sourceLinked": "1"])
        let pale = XMLElement("a:solidFill", [:], [value("a:srgbClr", "D9D9D9")])
        let line = XMLElement("c:spPr", [:], [XMLElement("a:ln", ["w": "9525"], [pale])])
        var names = start(categoryAxis, isLying ? "l" : "b")
        names.append(format)
        names += end(valueAxis)
        names += [value("c:auto", "1"), value("c:lblAlgn", "ctr"), value("c:lblOffset", "100")]
        names.append(value("c:noMultiLvlLbl", "0"))
        var numbers = start(valueAxis, isLying ? "b" : "l")
        numbers += [XMLElement("c:majorGridlines", [:], [line]), format]
        numbers += end(categoryAxis)
        numbers.append(value("c:crossBetween", "between"))
        return [XMLElement("c:catAx", [:], names), XMLElement("c:valAx", [:], numbers)]
    }

    private static func series(_ one: SheetChart.Series, number: Int, kind: SheetChart.Kind) -> XMLElement {
        var children = [value("c:idx", "\(number)"), value("c:order", "\(number)")]
        if let name = one.name {
            children.append(XMLElement("c:tx", [:], [XMLElement("c:strRef", [:], [text("c:f", name)])]))
        } else if let name = one.typedName {
            children.append(XMLElement("c:tx", [:], [text("c:v", name)]))
        }
        // The slices of a pie have colors of their own.
        if kind != .pie {
            let color = one.color.map(\.drawing) ?? value("a:schemeClr", "accent\(number % 6 + 1)")
            let fill = XMLElement("a:solidFill", [:], [color])
            let line = XMLElement("a:ln", ["w": "28575", "cap": "rnd"], [fill, XMLElement("a:round")])
            children.append(XMLElement("c:spPr", [:], [kind == .line ? line : fill]))
        }
        if kind == .line { children.append(XMLElement("c:marker", [:], [value("c:symbol", "none")])) }
        if kind == .columns || kind == .bars { children.append(value("c:invertIfNegative", "0")) }
        if let names = one.categories {
            children.append(XMLElement("c:cat", [:], [XMLElement("c:strRef", [:], [text("c:f", names)])]))
        }
        children.append(XMLElement("c:val", [:], [XMLElement("c:numRef", [:], [text("c:f", one.values)])]))
        if kind == .line { children.append(value("c:smooth", "0")) }
        return XMLElement("c:ser", [:], children)
    }
}

extension SheetColor {
    /// The color as drawings name it.
    fileprivate var drawing: XMLElement {
        switch self {
        case .rgb(let number): return XMLElement("a:srgbClr", ["val": String(format: "%06X", number)])
        case .indexed: return XMLElement("a:schemeClr", ["val": "accent1"])
        case .theme(let number, let tint):
            let names = ["bg1", "tx1", "bg2", "tx2"] + (1...6).map { "accent\($0)" }
            var color = XMLElement("a:schemeClr", ["val": names.indices.contains(number) ? names[number] : "accent1"])
            func share(_ name: String, _ part: Double) -> XMLElement {
                XMLElement(name, ["val": "\(Int((part * 100_000).rounded()))"])
            }
            if tint > 0 { color.children = [.element(share("a:lumMod", 1 - tint)), .element(share("a:lumOff", tint))] }
            if tint < 0 { color.children = [.element(share("a:lumMod", 1 + tint))] }
            return color
        }
    }
}
