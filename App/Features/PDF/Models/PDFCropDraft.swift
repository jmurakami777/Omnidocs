import PDFCore

/// The part of a page that stays visible, while the user drags its edges. "Left" and "above" are always meant as
/// people see the page.
struct PDFCropDraft: Equatable, Sendable {
    /// One of the dots around the part.
    struct Handle: Hashable, Identifiable, Sendable {
        enum Place: Hashable, Sendable {
            case start, middle, end
        }

        let column, row: Place

        var id: Self { self }

        static let all: [Handle] = [.start, .middle, .end].flatMap { (row: Place) in
            [Place.start, .middle, .end].map { Handle(column: $0, row: row) }
        }.filter { $0.column != .middle || $0.row != .middle }

        var title: String {
            switch (column, row) {
            case (.start, .start): "Upper left corner"
            case (.end, .start): "Upper right corner"
            case (.start, .end): "Lower left corner"
            case (.end, .end): "Lower right corner"
            case (.start, _): "Left edge"
            case (.end, _): "Right edge"
            case (_, .start): "Upper edge"
            default: "Lower edge"
            }
        }
    }

    /// Half an inch. Less would be a finger that slipped.
    private static let smallestSide = 36.0

    /// With everything that the user has turned.
    let page: PDFContents.Page
    private(set) var area: PDFArea

    /// - Parameter area: what is left of the page already.
    init(_ page: PDFContents.Page, area: PDFArea?) {
        self.page = page
        self.area = area ?? page.area
    }

    /// Nil for the whole page.
    var result: PDFArea? { area == page.area ? nil : area }

    mutating func reset() { area = page.area }

    /// - Parameter place: in a view that shows the whole page.
    mutating func drag(_ handle: Handle, to place: PDFPoint, in placement: PDFPlacement) {
        // The view counts downwards, so "y" is the upper edge here and "top" the lower one.
        let old = placement.place(of: area), all = placement.place(of: page.area)
        let least = min(Self.smallestSide * placement.scale, all.width, all.height)
        var (left, right, upper, lower) = (old.x, old.right, old.y, old.top)
        switch handle.column {
        case .start: left = min(max(place.x, all.x), right - least)
        case .end: right = max(min(place.x, all.right), left + least)
        case .middle: break
        }
        switch handle.row {
        case .start: upper = min(max(place.y, all.y), lower - least)
        case .end: lower = max(min(place.y, all.top), upper + least)
        case .middle: break
        }
        let new = PDFArea(
            from: placement.pagePoint(at: PDFPoint(x: left, y: upper)),
            to: placement.pagePoint(at: PDFPoint(x: right, y: lower))
        )
        // Without the tiny differences of the way there and back.
        area = new.isAlmost(page.area) ? page.area : new
    }

    /// Where a dot is in a view that shows the whole page.
    func place(of handle: Handle, in placement: PDFPlacement) -> PDFPoint {
        let part = placement.place(of: area)
        let x = switch handle.column {
        case .start: part.x
        case .middle: part.center.x
        case .end: part.right
        }
        let y = switch handle.row {
        case .start: part.y
        case .middle: part.center.y
        case .end: part.top
        }
        return PDFPoint(x: x, y: y)
    }

    /// For people who cannot drag. A positive distance makes the part larger.
    mutating func move(_ handle: Handle, outwardsBy distance: Double) {
        let placement = PDFPlacement(page, width: page.area.size(turn: page.turn).width)
        let place = place(of: handle, in: placement)
        func way(_ edge: Handle.Place) -> Double {
            switch edge {
            case .start: -distance
            case .middle: 0
            case .end: distance
            }
        }
        drag(handle, to: PDFPoint(x: place.x + way(handle.column), y: place.y + way(handle.row)), in: placement)
    }
}

extension PDFArea {
    fileprivate func isAlmost(_ other: PDFArea) -> Bool {
        [x - other.x, y - other.y, right - other.right, top - other.top].allSatisfy { abs($0) < 0.01 }
    }
}
