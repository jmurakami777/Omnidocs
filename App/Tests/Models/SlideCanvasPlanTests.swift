import Foundation
import SlideCore
import Testing
@testable import OmniDocs

struct SlideCanvasPlanTests {
    private let frame = SlideFrame(x: 100, y: 100, width: 200, height: 100)

    private func isNear(_ one: CGPoint, _ x: Double, _ y: Double) -> Bool {
        abs(Double(one.x) - x) < 0.01 && abs(Double(one.y) - y) < 0.01
    }

    @Test func otherSideStaysWhenACornerIsPulled() {
        let new = frame.pulled(.bottomRight, to: CGPoint(x: 400, y: 300), keepsShape: false)
        #expect(new.x == 100 && new.y == 100 && new.width == 300 && new.height == 200)
        let left = frame.pulled(.left, to: CGPoint(x: 50, y: 0), keepsShape: false)
        #expect(left.x == 50 && left.width == 250 && left.height == 100)
        // Not through the other side.
        #expect(frame.pulled(.right, to: CGPoint(x: 0, y: 0), keepsShape: false).width == 6)
    }

    /// On an iPhone this shape is 40 points high.
    @Test func middleOfASmallShapeIsFree() {
        let scale = 0.4, middle = frame.center
        let below = Double(frame.place(0, -1).y - middle.y) * scale
        #expect(abs(below) < 24 && frame.reach(ofHandlesAt: middle, usual: 24, scale) < abs(below))
        #expect(frame.reach(ofHandlesAt: middle, usual: 24, 4) == 24)
        #expect(frame.reach(ofHandlesAt: CGPoint(x: 200, y: 95), usual: 24, scale) == 24)
    }

    @Test func turnedShapesKeepTheirAnchor() {
        var turned = frame
        turned.rotation = 90
        let anchor = turned.place(-1, -1), corner = turned.place(1, 1)
        let new = turned.pulled(
            .bottomRight, to: CGPoint(x: Double(corner.x) - 50, y: Double(corner.y) + 80), keepsShape: false
        )
        #expect(isNear(new.place(-1, -1), Double(anchor.x), Double(anchor.y)))
        #expect(abs(new.width - 280) < 0.01 && abs(new.height - 150) < 0.01 && new.rotation == 90)
    }

    @Test func picturesKeepTheirShape() {
        let new = frame.pulled(.bottomRight, to: CGPoint(x: 500, y: 210), keepsShape: true)
        #expect(new.width == 400 && new.height == 200)
    }

    @Test func turnsAndStopsAtRightAngles() {
        #expect(frame.pulled(.rotation, to: CGPoint(x: 400, y: 152), keepsShape: false).rotation == 90)
        #expect(frame.pulled(.rotation, to: CGPoint(x: 200, y: 0), keepsShape: false).rotation == 0)
        #expect(frame.pulled(.rotation, to: CGPoint(x: 0, y: 150), keepsShape: false).rotation == 270)
    }

    @Test(arguments: [
        (CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 70)), (CGPoint(x: 110, y: 20), CGPoint(x: 10, y: 70)),
        (CGPoint(x: 110, y: 70), CGPoint(x: 10, y: 20)), (CGPoint(x: 10, y: 70), CGPoint(x: 110, y: 20)),
        (CGPoint(x: 10, y: 20), CGPoint(x: 110, y: 20)),
    ])
    func linesKnowTheirEnds(start: CGPoint, end: CGPoint) {
        let ends = SlideFrame.line(from: start, to: end).lineEnds
        #expect(isNear(ends.start, Double(start.x), Double(start.y)))
        #expect(isNear(ends.end, Double(end.x), Double(end.y)))
    }

    @Test func snapsToTheMiddleAndToOthers() {
        let size = CGSize(width: 960, height: 540), moved = SlideFrame(x: 377, y: 303, width: 200, height: 100)
        let other = CGRect(x: 0, y: 300, width: 50, height: 60)
        let (new, guides) = SlideGuides.snapped(moved, to: [other], on: size, reach: 5)
        #expect(new.x == 380 && new.y == 300 && guides.vertical == [480] && guides.horizontal == [300])
        let far = SlideGuides.snapped(SlideFrame(x: 20, y: 20, width: 9, height: 9), to: [], on: size, reach: 5)
        #expect(far.guides == SlideGuides())
    }
}
