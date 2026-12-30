#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
@testable import OOXMLCore
@testable import SlideCore
import Testing

/// Numbers at the end of all numbers, and other things that only a damaged file has.
struct DamagedDeckTests {
    private static let huge = ["9223372036854775807", "-9223372036854775808", "4294967295", "1e300", "nan", "-inf"]

    private func isFinite(_ point: CGPoint) -> Bool { point.x.isFinite && point.y.isFinite }

    private func isFinite(_ path: SlidePath) -> Bool {
        path.steps.allSatisfy { step in
            switch step {
            case .move(let point), .line(let point): isFinite(point)
            case .curve(let first, let second, let end): isFinite(first) && isFinite(second) && isFinite(end)
            case .close: true
            }
        }
    }

    @Test(arguments: huge) func readsShapesWithHugeNumbers(_ number: String) throws {
        let list = "<a:pPr lvl=\"\(number)\"><a:buAutoNum type=\"arabicPeriod\" startAt=\"\(number)\"/></a:pPr>"
        let run = "<a:r><a:rPr sz=\"\(number)\" spc=\"\(number)\" baseline=\"\(number)\"/><a:t>가</a:t></a:r>"
        let text = String(repeating: "<a:p>\(list)\(run)</a:p>", count: 3)
        let own = TestDeck.shape(5, 0, 0, 300, 300, text: text, place: " rot=\"\(number)\"")
        var deck = try TestDeck.deck(own + own.replacing("id=\"5\"", with: "id=\"\(number)\""))
        deck.presentation["firstSlideNum"] = number
        let id = deck.slides[0].id, scene = try #require(deck.scene(of: id))
        #expect(scene.items.count == 2)
        #expect(scene.item(5)?.text?.paragraphs.allSatisfy { $0.runs[0].look.size >= 1 } == true)
        // New things still find a number.
        let copy = try #require(try deck.duplicateSlide(id))
        #expect(try TestDeck.reopened(deck).scene(of: copy)?.items.count == 2)
    }

    @Test(arguments: huge) func drawsOutlinesWithHugeNumbers(_ number: String) throws {
        let xml = try XMLElement(Data("""
            <p:spPr xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" \
            xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:custGeom><a:gdLst>\
            <a:gd name="x1" fmla="*/ w \(number) 1"/></a:gdLst><a:pathLst><a:path w="\(number)" h="50">\
            <a:moveTo><a:pt x="x1" y="\(number)"/></a:moveTo>\
            <a:arcTo wR="10" hR="10" stAng="\(number)" swAng="\(number)"/>\
            <a:arcTo wR="x1" hR="\(number)" stAng="x1" swAng="x1"/></a:path></a:pathLst></a:custGeom></p:spPr>
            """.utf8))
        let shape = try #require(ShapeGeometry(xml, size: CGSize(width: 200, height: 200)))
        #expect(shape.paths.allSatisfy(isFinite))
        #expect(shape.paths.allSatisfy { $0.steps.count < 20 })
    }

    @Test func aDrawingInsideItselfEnds() throws {
        let frame = """
        <p:graphicFrame><p:nvGraphicFramePr><p:cNvPr id="9" name="SmartArt"/><p:cNvGraphicFramePr/><p:nvPr/>\
        </p:nvGraphicFramePr><p:xfrm><a:off x="0" y="0"/><a:ext cx="1270000" cy="1270000"/></p:xfrm><a:graphic>\
        <a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/diagram"><dgm:relIds \
        xmlns:dgm="http://schemas.openxmlformats.org/drawingml/2006/diagram" r:dm="rId90"/></a:graphicData>\
        </a:graphic></p:graphicFrame>
        """
        var deck = try TestDeck.deck(frame)
        let names = SlideParts.names.map { "\($0.name)=\"\($0.value)\"" }.joined(separator: " ")
        let space = "http://schemas.microsoft.com/office/drawing/2008/diagram"
        let model = PartName("/ppt/diagrams/data1.xml"), drawing = PartName("/ppt/diagrams/drawing1.xml")
        let start = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
        func links(of part: PartName) throws -> Relationships {
            Relationships(try XMLElement(Data("""
                <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
                <Relationship Id="rId90" Type="\(start)diagramData" Target="/ppt/diagrams/data1.xml"/>\
                <Relationship Id="rId91" Type="\(start)diagramDrawing" Target="/ppt/diagrams/drawing1.xml"/>\
                </Relationships>
                """.utf8)), of: part)
        }
        deck.package.set(Data("""
            <dgm:dataModel \(names) xmlns:dgm="http://schemas.openxmlformats.org/drawingml/2006/diagram" \
            xmlns:dsp="\(space)"><dsp:dataModelExt relId="rId91"/></dgm:dataModel>
            """.utf8), for: model, type: "application/xml")
        deck.package.set(Data("""
            <dsp:drawing \(names) xmlns:dsp="\(space)"><dsp:spTree>\(frame)</dsp:spTree></dsp:drawing>
            """.utf8), for: drawing, type: "application/xml")
        deck.package.set(try links(of: drawing), of: drawing)
        deck.slides[0].relationships = try links(of: deck.slides[0].part)
        #expect(deck.scene(of: deck.slides[0].id) != nil)
    }
}
