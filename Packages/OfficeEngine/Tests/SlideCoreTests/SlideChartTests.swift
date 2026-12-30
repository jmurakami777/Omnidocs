import Foundation
import OOXMLCore
@testable import SlideCore
import Testing

struct SlideChartTests {
    private static let part = PartName("/ppt/charts/chart1.xml")
    private static let space = """
        xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" \
        xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"
        """

    private func series(_ name: String, _ values: [Double?], look: String = "", points: String = "") -> String {
        let numbers = values.enumerated().compactMap { index, value in
            value.map { "<c:pt idx=\"\(index)\"><c:v>\($0)</c:v></c:pt>" }
        }.joined()
        let words = ["Ýanwar", "Февраль", "3월"].enumerated().map { index, word in
            "<c:pt idx=\"\(index)\"><c:v>\(word)</c:v></c:pt>"
        }.joined()
        return """
            <c:ser><c:tx><c:strRef><c:f>A1</c:f><c:strCache><c:pt idx="0"><c:v>\(name)</c:v></c:pt>\
            </c:strCache></c:strRef></c:tx>\(look)\(points)\
            <c:cat><c:strRef><c:f>B1</c:f><c:strCache>\(words)</c:strCache></c:strRef>\
            </c:cat><c:val><c:numRef><c:f>C1</c:f><c:numCache>\(numbers)</c:numCache></c:numRef></c:val></c:ser>
            """
    }

    /// Puts it into a slide, as PowerPoint does.
    private func chart(_ plot: String, more: String = "") throws -> SlideChart? {
        let frame = """
            <p:graphicFrame xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart"><p:nvGraphicFramePr>\
            <p:cNvPr id="9" name="Chart"/><p:cNvGraphicFramePr/><p:nvPr/></p:nvGraphicFramePr><p:xfrm>\
            <a:off x="0" y="0"/><a:ext cx="2540000" cy="1270000"/></p:xfrm><a:graphic><a:graphicData \
            uri="http://schemas.openxmlformats.org/drawingml/2006/chart"><c:chart r:id="rId77"/></a:graphicData>\
            </a:graphic></p:graphicFrame>
            """
        var deck = try TestDeck.deck(frame)
        let inside = "<c:chart>\(more)<c:plotArea>\(plot)</c:plotArea></c:chart>"
        let xml = "<c:chartSpace \(Self.space)>\(inside)</c:chartSpace>"
        deck.package.set(
            Data(xml.utf8), for: Self.part, type: "application/vnd.openxmlformats-officedocument.drawingml.chart+xml"
        )
        let slide = deck.slides[0].id, link = deck.slides[0].relationships.add("chart", to: Self.part)
        deck.changeTree(of: slide) { Self.linked($0, link) }
        let item = try #require(deck.scene(of: slide)?.item(9))
        #expect(item.content == .chart(Self.part))
        return deck.chart(Self.part, on: slide)
    }

    private static func linked(_ xml: XMLElement, _ link: String) -> XMLElement {
        var copy = xml
        if copy.name == "c:chart" { copy["r:id"] = link }
        copy.children = copy.children.map { child in
            if case .element(let element) = child { .element(linked(element, link)) } else { child }
        }
        return copy
    }

    @Test func readsColumns() throws {
        let look = "<c:spPr><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></c:spPr>"
        let found = try chart(
            "<c:barChart><c:barDir val=\"col\"/><c:grouping val=\"clustered\"/>"
                + series("Gaz", [10, nil, 30], look: look) + series("Нефть", [-5, 12, 7]) + "</c:barChart><c:catAx/>",
            more: "<c:title><c:tx><c:rich><a:p><a:r><a:t>Eksport</a:t></a:r></a:p></c:rich></c:tx></c:title><c:legend/>"
        )
        let chart = try #require(found)
        #expect(chart.kind == .columns && chart.grouping == .beside && chart.hasLegend && chart.title == "Eksport")
        #expect(chart.categories == ["Ýanwar", "Февраль", "3월"] && chart.series.map(\.name) == ["Gaz", "Нефть"])
        #expect(chart.series[0].values == [10, nil, 30] && chart.series[0].color != chart.series[1].color)
        #expect(chart.range == -5...30 && chart.count == 3)
        #expect(chart.steps == [-10, 0, 10, 20, 30])
    }

    @Test func groupsNumbers() throws {
        func plot(_ grouping: String) throws -> SlideChart {
            let both = series("A", [10, 20, 30]) + series("B", [5, -4, 30])
            let found = try chart(
                "<c:barChart><c:barDir val=\"bar\"/><c:grouping val=\"\(grouping)\"/>\(both)</c:barChart>"
            )
            return try #require(found)
        }
        let stacked = try plot("stacked"), shares = try plot("percentStacked")
        #expect(stacked.kind == .bars && stacked.range == -4...60)
        #expect(shares.grouping == .shares && shares.range == 0...1)
        #expect(shares.steps.first == 0 && shares.steps.last == 1)
    }

    @Test func readsPiesAndLines() throws {
        let point = """
            <c:dPt><c:idx val="1"/><c:spPr><a:solidFill><a:srgbClr val="00FF00"/></a:solidFill></c:spPr></c:dPt>
            """
        let ring = try #require(try chart(
            "<c:doughnutChart>\(series("Paý", [1, 2, 3], points: point))<c:holeSize val=\"60\"/></c:doughnutChart>",
            more: "<c:title/>"
        ))
        #expect(ring.kind == .pie && ring.hole == 0.6 && ring.sliceColors.count == 3 && ring.title == "Paý")
        #expect(Set(ring.sliceColors).count == 3 && !ring.hasLegend)
        let look = "<c:spPr><a:ln w=\"12700\"><a:solidFill><a:srgbClr val=\"FF0000\"/></a:solidFill></a:ln></c:spPr>"
        let line = try #require(try chart("<c:lineChart>\(series("A", [0, 0, 0], look: look))</c:lineChart>"))
        let area = try #require(try chart("<c:areaChart>\(series("A", [0, 0, 0]))</c:areaChart>"))
        #expect(line.kind == .line && area.kind == .area && line.series[0].color != area.series[0].color)
        #expect(line.range == 0...1 && line.title == nil)
    }

    @Test func saysWhenItCannotDraw() throws {
        let one = series("A", [1, 2, 3])
        #expect(try chart("<c:barChart>\(one)</c:barChart><c:lineChart>\(one)</c:lineChart>") == nil)
        #expect(try chart("<c:radarChart>\(one)</c:radarChart>") == nil)
        #expect(try chart("<c:barChart></c:barChart>") == nil)
    }
}
