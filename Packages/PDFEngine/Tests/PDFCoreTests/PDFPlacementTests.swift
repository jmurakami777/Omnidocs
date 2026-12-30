import PDFCore
import Testing

struct PDFPlacementTests {
    /// A page that does not begin at 0, 0, shown at double its size.
    private static func placement(turn: Int) -> PDFPlacement {
        let page = PDFContents.Page(area: PDFArea(x: 10, y: 20, width: 100, height: 200), turn: turn)
        return PDFPlacement(page, width: turn % 180 == 0 ? 200 : 400)
    }

    /// Where the lower left corner of the paper is on the screen after it was turned clockwise.
    @Test(arguments: [(0, 0.0, 400.0), (90, 0.0, 0.0), (180, 200.0, 0.0), (270, 400.0, 200.0)])
    func followsTheTurn(turn: Int, x: Double, y: Double) {
        let placement = Self.placement(turn: turn)
        #expect(placement.scale == 2)
        #expect(placement.place(of: PDFPoint(x: 10, y: 20)) == PDFPoint(x: x, y: y))
        #expect(placement.pagePoint(at: PDFPoint(x: x, y: y)) == PDFPoint(x: 10, y: 20))
    }

    @Test(arguments: [0, 90, 180, 270])
    func leadsBack(turn: Int) {
        let placement = Self.placement(turn: turn), point = PDFPoint(x: 37, y: 151)
        #expect(placement.pagePoint(at: placement.place(of: point)) == point)
        // Everything on the page is on the screen, and nothing changes its size.
        let screen = PDFArea(x: 0, y: 0, width: turn % 180 == 0 ? 200 : 400, height: turn % 180 == 0 ? 400 : 200)
        #expect(placement.place(of: placement.page.area) == screen)
        let part = placement.place(of: PDFArea(x: 20, y: 30, width: 5, height: 8))
        #expect([part.width, part.height] == (turn % 180 == 0 ? [10, 16] : [16, 10]))
    }

    @Test func survivesAViewWithoutASize() {
        let page = PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 100, height: 200))
        #expect(PDFPlacement(page, width: 0).scale == 1)
        #expect(PDFPlacement(PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 0, height: 0)), width: 50).scale == 1)
        #expect(PDFPoint(x: -5, y: 300).moved(inside: page.area) == PDFPoint(x: 0, y: 200))
    }
}
