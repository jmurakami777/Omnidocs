#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore
import Testing
@testable import SlideCore

@Suite struct GeometryTests {
    private func points(_ paths: [SlidePath]) -> [CGPoint] {
        paths.flatMap(\.steps).flatMap { step -> [CGPoint] in
            switch step {
            case .move(let point), .line(let point): [point]
            case .curve(let first, let second, let end): [first, second, end]
            case .close: []
            }
        }
    }

    private func isNear(_ one: Double, _ other: Double, _ far: Double = 0.01) -> Bool { abs(one - other) <= far }

    @Test func ellipseTouchesAllSides() throws {
        let shape = ShapeGeometry(preset: "ellipse", [:], size: CGSize(width: 200, height: 100))
        let points = points(shape.paths)
        #expect(!shape.isReplaced)
        let left = points.map(\.x).min() ?? 0, right = points.map(\.x).max() ?? 0
        let top = points.map(\.y).min() ?? 0, bottom = points.map(\.y).max() ?? 0
        #expect(isNear(left, 0) && isNear(right, 200) && isNear(top, 0) && isNear(bottom, 100))
        guard case .move(let start) = shape.paths[0].steps[0] else { Issue.record("No start"); return }
        let end = points.last ?? .zero
        #expect(isNear(start.x, end.x) && isNear(start.y, end.y))
        // The text stands in the largest rectangle inside.
        #expect(isNear(shape.text.minX, 100 - 100 * 0.70710678) && isNear(shape.text.width, 141.42, 0.1))
    }

    @Test func roundCornersFollowTheirNumber() {
        let size = CGSize(width: 200, height: 100)
        let shape = ShapeGeometry(preset: "roundRect", ["adj": "val 50000"], size: size)
        guard case .move(let start) = shape.paths[0].steps[0] else { Issue.record("No start"); return }
        #expect(isNear(start.y, 50))
    }

    @Test func arrowHasSevenCorners() {
        let shape = ShapeGeometry(preset: "rightArrow", [:], size: CGSize(width: 200, height: 100))
        let points = points(shape.paths)
        #expect(points.count == 7)
        #expect(points.contains { isNear($0.x, 200) && isNear($0.y, 50) })
        #expect(points.contains { isNear($0.x, 150) && isNear($0.y, 0) })
    }

    @Test func allShapesAreInTheirPlace() {
        // The points that pull at the curves of a heart lie outside, the curves do not.
        let calls: Set = ["wedgeRectCallout", "wedgeRoundRectCallout", "wedgeEllipseCallout", "heart"]
        for text in ShapeTexts.all {
            let name = text.split(separator: "|")[0].trimmingCharacters(in: .whitespaces)
            for size in [CGSize(width: 200, height: 100), CGSize(width: 60, height: 240)] {
                let shape = ShapeGeometry(preset: name, [:], size: size), points = points(shape.paths)
                #expect(!shape.isReplaced && points.count > 1, "\(name)")
                let area = CGRect(origin: .zero, size: size).insetBy(dx: -size.width * 0.16, dy: -size.height * 0.16)
                let outside = points.filter { !area.contains($0) }
                #expect(outside.isEmpty || calls.contains(name), "\(name): \(outside.prefix(2))")
                let inner = CGRect(origin: .zero, size: size).insetBy(dx: -1, dy: -1)
                #expect(inner.contains(shape.text), "\(name): \(shape.text)")
            }
        }
    }

    @Test func unknownShapeIsARectangle() {
        let shape = ShapeGeometry(preset: "gear9", [:], size: CGSize(width: 20, height: 10))
        #expect(shape.isReplaced)
        #expect(points(shape.paths).count == 4)
    }

    @Test func ownShapesAreCalculated() throws {
        let xml = try XMLElement(Data("""
            <p:spPr xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" \
            xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><a:custGeom><a:gdLst>\
            <a:gd name="x1" fmla="*/ w 1 2"/></a:gdLst><a:rect l="0" t="0" r="x1" b="b"/><a:pathLst>\
            <a:path w="100" h="50"><a:moveTo><a:pt x="0" y="0"/></a:moveTo><a:lnTo><a:pt x="100" y="50"/></a:lnTo>\
            <a:quadBezTo><a:pt x="50" y="50"/><a:pt x="0" y="25"/></a:quadBezTo><a:close/></a:path></a:pathLst>\
            </a:custGeom></p:spPr>
            """.utf8))
        let found = ShapeGeometry(xml, size: CGSize(width: 200, height: 200))
        let shape = try #require(found)
        #expect(shape.paths[0].steps[1] == .line(CGPoint(x: 200, y: 200)))
        #expect(isNear(shape.text.width, 100))
        #expect(shape.paths[0].steps.last == .close)
    }

    @Test func turnedFramesKnowTheirArea() {
        let frame = SlideFrame(x: 100, y: 100, width: 200, height: 100, rotation: 90)
        #expect(isNear(frame.bounds.width, 100) && isNear(frame.bounds.height, 200))
        #expect(frame.contains(CGPoint(x: 200, y: 60)))
        #expect(!frame.contains(CGPoint(x: 110, y: 150)))
    }
}
