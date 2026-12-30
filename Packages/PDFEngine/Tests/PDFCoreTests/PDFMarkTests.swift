import Foundation
import PDFCore
import Testing

struct PDFGeometryTests {
    private let page = PDFArea(x: 0, y: 0, width: 600, height: 800)

    @Test func areasCanBeDrawnInAnyDirection() {
        let area = PDFArea(from: PDFPoint(x: 50, y: 90), to: PDFPoint(x: 20, y: 30))
        #expect(area == PDFArea(x: 20, y: 30, width: 30, height: 60))
        #expect(area.top == 90 && area.right == 50)
        #expect(area.contains(PDFPoint(x: 50, y: 30)))
        #expect(!area.contains(PDFPoint(x: 51, y: 30)))
    }

    @Test func areasStayOnThePage() {
        let outside = PDFArea(x: 580, y: -40, width: 100, height: 50)
        #expect(outside.moved(inside: page) == PDFArea(x: 500, y: 0, width: 100, height: 50))
        let tooLarge = PDFArea(x: 10, y: 10, width: 900, height: 900)
        #expect(tooLarge.moved(inside: page) == PDFArea(x: 0, y: -100, width: 900, height: 900))
    }

    @Test func areasGrowAndShrink() {
        let area = PDFArea(x: 10, y: 10, width: 20, height: 4)
        #expect(area.grown(by: 5) == PDFArea(x: 5, y: 5, width: 30, height: 14))
        #expect(area.grown(by: -5) == PDFArea(x: 15, y: 12, width: 10, height: 0))
        let far = PDFArea(x: 0, y: 50, width: 1, height: 1), near = PDFArea(x: 25, y: 0, width: 50, height: 50)
        #expect(area.united(with: far) == PDFArea(x: 0, y: 10, width: 30, height: 41))
        #expect(area.intersection(with: near) == PDFArea(x: 25, y: 10, width: 5, height: 4))
        #expect(area.intersection(with: PDFArea(x: 30, y: 0, width: 50, height: 50)) == nil)
    }

    @Test func partsAndPlacesAreOpposites() {
        let area = PDFArea(x: 100, y: 200, width: 50, height: 10), point = PDFPoint(x: 125, y: 209)
        #expect(area.part(of: point) == PDFPoint(x: 0.5, y: 0.9))
        #expect(area.point(at: area.part(of: point)) == point)
        #expect(PDFArea(x: 1, y: 1, width: 0, height: 0).part(of: point) == PDFPoint(x: 0, y: 0))
    }
}

struct PDFMarkTests {
    private let page = PDFPageID(0)

    private func strokes(of mark: PDFMark) -> [PDFStroke] {
        if case .drawing(let strokes) = mark.content { strokes } else { [] }
    }

    @Test func drawingsMoveAndGrow() throws {
        let points = [PDFPoint(x: 100, y: 100), PDFPoint(x: 150, y: 180), PDFPoint(x: 200, y: 100)]
        let mark = try #require(PDFMark.drawing([points], on: page, color: .blue, lineWidth: 4))
        #expect(mark.area == PDFArea(x: 97, y: 97, width: 106, height: 86))
        let larger = mark.dragging(.corner(isRight: true, isTop: false), to: PDFPoint(x: 309, y: 183))
        // The shape stays, the opposite corner too.
        #expect(larger.area == PDFArea(x: 97, y: 11, width: 212, height: 172))
        #expect(larger.lineWidth == 8)
        #expect(larger.isHit(at: larger.area.point(at: mark.area.part(of: points[1])), tolerance: 1))
        #expect(PDFMark.drawing([[]], on: page, color: .blue, lineWidth: 4) == nil)
    }

    @Test func aDotIsADrawing() throws {
        let mark = try #require(PDFMark.drawing([[PDFPoint(x: 5, y: 5)]], on: page, color: .red, lineWidth: 3))
        #expect(mark.area == PDFArea(x: 2.5, y: 2.5, width: 5, height: 5))
        #expect(mark.isHit(at: PDFPoint(x: 6, y: 5), tolerance: 0))
        #expect(!mark.isHit(at: PDFPoint(x: 9, y: 5), tolerance: 2))
    }

    /// A pen sends hundreds of points a second.
    @Test func leavesOutPointsThatChangeNothing() throws {
        let line = (0..<1000).map { PDFPoint(x: Double($0), y: 10) } + [PDFPoint(x: 999, y: 500)]
        let mark = try #require(PDFMark.drawing([line], on: page, color: .red, lineWidth: 2))
        #expect(strokes(of: mark).map(\.points.count) == [3])
    }

    @Test func aSignatureKeepsItsShape() {
        let strokes = [PDFStroke(points: [PDFPoint(x: 0, y: 0), PDFPoint(x: 1, y: 1)], width: 0.02)]
        let mark = PDFMark.drawing(
            strokes, ratio: 3, width: 150, around: PDFPoint(x: 300, y: 100), on: page, color: .black
        )
        #expect(mark.area == PDFArea(x: 225, y: 75, width: 150, height: 50))
        #expect(mark.lineWidth == 3)
    }

    @Test func knowsWhatIsTouched() {
        let area = PDFArea(x: 100, y: 100, width: 100, height: 100)
        let line = PDFMark(
            page: page, content: .line(from: PDFPoint(x: 0, y: 1), to: PDFPoint(x: 1, y: 0), hasArrow: true),
            area: area, color: .red, lineWidth: 2
        )
        #expect(line.isHit(at: PDFPoint(x: 150, y: 150), tolerance: 5))
        #expect(!line.isHit(at: PDFPoint(x: 110, y: 110), tolerance: 5))

        let words = PDFMark(
            page: page, content: .highlight([
                PDFArea(x: 100, y: 180, width: 100, height: 20), PDFArea(x: 100, y: 100, width: 20, height: 20),
            ]), area: area, color: .yellow
        )
        #expect(words.isHit(at: PDFPoint(x: 190, y: 190), tolerance: 4))
        #expect(!words.isHit(at: PDFPoint(x: 190, y: 110), tolerance: 4))
        #expect(!words.canMove && words.handles.isEmpty && words.hasColor)
    }

    @Test func changesOneThingAtATime() {
        let mark = PDFMark(
            page: page, content: .text("Салам", size: 12), area: PDFArea(x: 0, y: 0, width: 80, height: 20),
            color: .black, origin: PDFMark.Origin(page: page, index: 3)
        )
        let changed = mark.with(text: "Sözüň soňy").with(textSize: 18).with(color: .red)
        #expect(changed.content == .text("Sözüň soňy", size: 18))
        #expect(changed.color == .red && changed.id == mark.id && changed.origin == mark.origin)
        #expect(changed.with(area: PDFArea(x: 5, y: 5, width: 10, height: 90)).area.height == 90)

        let copy = changed.duplicate(inside: PDFArea(x: 0, y: 0, width: 100, height: 100))
        #expect(copy.id != mark.id && copy.origin == nil && copy.content == changed.content)
        #expect(copy.area == PDFArea(x: 14, y: 0, width: 80, height: 20))
        #expect(PDFMark(page: page, content: .note("메모"), area: mark.area, color: .red).with(text: "a").text == "a")
        #expect(PDFMark(page: page, content: .stamp("A"), area: mark.area, color: .red).with(text: "B").text == "B")
        #expect(PDFMark(page: page, content: .rectangle, area: mark.area, color: .red).with(text: "a").text == nil)
    }

    @Test func aThickerPenKeepsTheDrawing() throws {
        let points = [PDFPoint(x: 0, y: 0), PDFPoint(x: 100, y: 0)]
        let mark = try #require(PDFMark.drawing([points], on: page, color: .blue, lineWidth: 2)).with(lineWidth: 10)
        #expect(mark.lineWidth == 10)
        #expect(abs((strokes(of: mark).first?.width ?? 0) * mark.area.width - 10) < 0.0001)
    }
}
