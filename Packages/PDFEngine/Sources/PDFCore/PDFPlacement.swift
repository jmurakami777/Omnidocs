/// Where the places of a page are in a view that shows all of it. The view counts from its upper left corner, and the
/// page can lie on its side there.
public struct PDFPlacement: Hashable, Sendable {
    public let page: PDFContents.Page
    /// Units of the view for one unit of the page.
    public let scale: Double

    public init(_ page: PDFContents.Page, width: Double) {
        self.page = page
        let size = page.area.size(turn: page.turn)
        scale = size.width > 0 && width > 0 ? width / size.width : 1
    }

    private var corner: PDFPoint { page.area.upperLeft(turn: page.turn) }

    /// What the view shows at this place.
    public func pagePoint(at place: PDFPoint) -> PDFPoint {
        corner.moved(right: place.x / scale, down: place.y / scale, turn: page.turn)
    }

    /// Where the view shows this point of the page.
    public func place(of point: PDFPoint) -> PDFPoint {
        PDFPoint(
            x: point.distance(rightOf: corner, turn: page.turn) * scale,
            y: point.distance(below: corner, turn: page.turn) * scale
        )
    }

    /// Where the view shows this part of the page.
    public func place(of area: PDFArea) -> PDFArea {
        PDFArea(from: place(of: PDFPoint(x: area.x, y: area.y)), to: place(of: PDFPoint(x: area.right, y: area.top)))
    }
}
