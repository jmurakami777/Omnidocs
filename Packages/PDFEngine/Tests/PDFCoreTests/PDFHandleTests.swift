import Foundation
import PDFCore
import Testing

struct PDFTurnedPageTests {
    private static let area = PDFArea(x: 100, y: 200, width: 60, height: 20)

    /// The corner that people see at the upper left, and where something 30 wide and 10 high goes from there.
    @Test(arguments: [
        (0, PDFPoint(x: 100, y: 220), PDFArea(x: 100, y: 210, width: 30, height: 10)),
        (90, PDFPoint(x: 100, y: 200), PDFArea(x: 100, y: 200, width: 10, height: 30)),
        (180, PDFPoint(x: 160, y: 200), PDFArea(x: 130, y: 200, width: 30, height: 10)),
        (270, PDFPoint(x: 160, y: 220), PDFArea(x: 150, y: 190, width: 10, height: 30)),
    ])
    func thingsStandUpright(turn: Int, corner: PDFPoint, expected: PDFArea) {
        let area = Self.area
        #expect(area.upperLeft(turn: turn) == corner)
        let new = PDFArea(upperLeft: corner, width: 30, height: 10, turn: turn)
        #expect(new == expected && new.upperLeft(turn: turn) == corner)
        #expect(new.size(turn: turn) == PDFSize(width: 30, height: 10))
        #expect(PDFArea(center: new.center, width: 30, height: 10, turn: turn) == new)

        let corners = area.corners(turn: turn), size = area.size(turn: turn)
        #expect(corners[3] == corner && PDFArea(around: corners) == area)
        #expect(corners[1].distance(rightOf: corners[0], turn: turn) == size.width)
        #expect(corners[0].distance(rightOf: corners[3], turn: turn) == 0)
        #expect(corner.moved(right: 0, down: size.height, turn: turn) == corners[0])
        #expect(area.point(at: PDFPoint(x: 1, y: 0), turn: turn) == corners[1])
        #expect(area.point(at: PDFPoint(x: 0.5, y: 0.5), turn: turn) == area.center)
    }
}

struct PDFHandleTests {
    private let page = PDFPageID(0)
    private let area = PDFArea(x: 100, y: 200, width: 60, height: 20)

    private func mark(_ content: PDFMark.Content, turn: Int = 0) -> PDFMark {
        PDFMark(page: page, content: content, area: area, color: .red, lineWidth: 2, turn: turn)
    }

    @Test func cornersCanBeDragged() {
        let mark = mark(.rectangle), corner = PDFHandle.corner(isRight: false, isTop: true)
        #expect(mark.handles.count == 4)
        #expect(mark.handles.first { $0.handle == corner }?.place == PDFPoint(x: 100, y: 220))
        let larger = mark.dragging(corner, to: PDFPoint(x: 80, y: 260))
        #expect(larger.area == PDFArea(x: 80, y: 200, width: 80, height: 60) && larger.lineWidth == 2)
        // Never too small to be touched again, also when the finger goes too far.
        let smallest = mark.dragging(corner, to: PDFPoint(x: 900, y: 0))
        #expect(smallest.area == PDFArea(x: 150, y: 200, width: 10, height: 10))
    }

    @Test func stampsKeepTheirShape() {
        let larger = mark(.stamp("OK")).dragging(.corner(isRight: true, isTop: true), to: PDFPoint(x: 220, y: 0))
        #expect(larger.area == PDFArea(x: 100, y: 200, width: 120, height: 40))
    }

    @Test(arguments: [0, 90, 180, 270])
    func textsGetWider(turn: Int) throws {
        let mark = mark(.text("Aşgabat", size: 12), turn: turn), corner = area.upperLeft(turn: turn)
        let width = area.size(turn: turn).width, height = area.size(turn: turn).height
        #expect(mark.handles.map(\.handle) == [.side(isRight: false), .side(isRight: true)])
        let right = try #require(mark.handles.last)
        #expect(right.place == corner.moved(right: width, down: height / 2, turn: turn))

        let wider = mark.dragging(right.handle, to: right.place.moved(right: 25, turn: turn))
        #expect(wider.area.size(turn: turn) == PDFSize(width: width + 25, height: height))
        #expect(wider.area.upperLeft(turn: turn) == corner)
        let left = try #require(mark.handles.first)
        let other = mark.dragging(left.handle, to: left.place.moved(right: -25, turn: turn))
        #expect(other.area.size(turn: turn) == PDFSize(width: width + 25, height: height))
        #expect(other.area.upperLeft(turn: turn) == corner.moved(right: -25, turn: turn))
    }

    @Test func linesHaveTwoEnds() throws {
        let (content, area) = PDFMark.line(from: PDFPoint(x: 10, y: 50), to: PDFPoint(x: 90, y: 50), hasArrow: true)
        let mark = PDFMark(page: page, content: content, area: area, color: .red)
        #expect(area == PDFArea(x: 9, y: 49, width: 82, height: 2) && mark.handles.count == 2)
        let last = try #require(mark.handles.last)
        #expect(last.place.distance(to: PDFPoint(x: 90, y: 50)) < 0.001)
        let moved = mark.dragging(last.handle, to: PDFPoint(x: 30, y: 10))
        #expect(moved.handles[0].place.distance(to: PDFPoint(x: 10, y: 50)) < 0.001)
        #expect(moved.handles[1].place.distance(to: PDFPoint(x: 30, y: 10)) < 0.001)
        let first = moved.dragging(.end(isLast: false), to: PDFPoint(x: 0, y: 0))
        #expect(first.handles[0].place.distance(to: PDFPoint(x: 0, y: 0)) < 0.001)
        #expect(self.mark(.rectangle).dragging(.end(isLast: true), to: PDFPoint(x: 0, y: 0)).area == self.area)
    }

    @Test func someThingsCannotBeDragged() {
        for content in [PDFMark.Content.note(""), .highlight([area]), .cover([area]), .other("Link")] {
            #expect(mark(content).handles.isEmpty)
        }
        #expect(mark(.cover([area])).isHit(at: area.center, tolerance: 0) && !mark(.cover([area])).hasColor)
    }

    @Test(arguments: [0, 90, 180, 270])
    func copiesLieFurtherDown(turn: Int) {
        let copy = mark(.stamp("OK"), turn: turn).duplicate(inside: PDFArea(x: 0, y: 0, width: 600, height: 800))
        let corner = area.upperLeft(turn: turn).moved(right: 14, down: 14, turn: turn)
        #expect(copy.area.upperLeft(turn: turn) == corner && copy.turn == turn)
    }
}
