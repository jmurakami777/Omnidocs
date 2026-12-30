import Foundation
import FormulaCore
import OOXMLCore

/// Something that lies over the cells.
public struct SheetObject: Identifiable, Hashable, Sendable {
    public enum Content: Hashable, Sendable {
        case chart(SheetChart)
        /// The name to ask `Workbook.media` for.
        case picture(String)
        /// The app keeps it, and shows only where it is.
        case other(String)
    }

    /// Where it stands among the objects of its sheet.
    public let id: Int
    public let place: Place
    public let content: Content
    /// What somebody has written for people who cannot see it.
    public let explanation: String?

    /// The corners follow the cells under them.
    public struct Place: Hashable, Sendable {
        public struct Corner: Hashable, Sendable {
            public var cell: CellPosition
            /// Points from the upper left corner of the cell.
            public var x: Double
            public var y: Double

            public init(cell: CellPosition, x: Double = 0, y: Double = 0) {
                self.cell = cell
                self.x = x
                self.y = y
            }
        }

        public enum Size: Hashable, Sendable {
            case to(Corner)
            case points(width: Double, height: Double)
        }

        public var start: Corner
        public var size: Size

        public init(start: Corner, size: Size) {
            self.start = start
            self.size = size
        }

        /// - Parameter box: in points from the upper left corner of the sheet.
        public init(_ box: SheetBox, columns: SheetAxis, rows: SheetAxis) {
            func corner(_ x: Double, _ y: Double) -> Corner {
                let cell = CellPosition(row: rows.index(at: y), column: columns.index(at: x))
                let left = max(0, x - columns.start(of: cell.column)), top = max(0, y - rows.start(of: cell.row))
                return Corner(cell: cell, x: left, y: top)
            }
            let x = max(0, box.x), y = max(0, box.y)
            start = corner(x, y)
            size = .to(corner(x + max(box.width, 1), y + max(box.height, 1)))
        }

        public func box(columns: SheetAxis, rows: SheetAxis) -> SheetBox {
            func position(_ corner: Corner) -> (x: Double, y: Double) {
                // The cell can have become smaller since.
                let x = min(corner.x, columns.size(of: corner.cell.column))
                let y = min(corner.y, rows.size(of: corner.cell.row))
                return (columns.start(of: corner.cell.column) + x, rows.start(of: corner.cell.row) + y)
            }
            let first = position(start)
            switch size {
            case .points(let width, let height):
                return SheetBox(x: first.x, y: first.y, width: width, height: height)
            case .to(let corner):
                let last = position(corner)
                return SheetBox(
                    x: first.x, y: first.y, width: max(0, last.x - first.x), height: max(0, last.y - first.y)
                )
            }
        }
    }
}

// MARK: Reading

extension SheetObject {
    static let anchors = ["xdr:twoCellAnchor", "xdr:oneCellAnchor", "xdr:absoluteAnchor"]
    private static let pointsForUnit = 1.0 / 12_700

    static func points(_ text: String?) -> Double { (text.flatMap { FileNumber.decimal($0) } ?? 0) * pointsForUnit }
    static func units(_ points: Double) -> String { "\(Int((min(max(points, 0), 1e6) / pointsForUnit).rounded()))" }

    fileprivate static func place(_ anchor: XMLElement) -> Place? {
        let size = Place.Size.points(
            width: points(anchor.first("xdr:ext")?["cx"]), height: points(anchor.first("xdr:ext")?["cy"])
        )
        if anchor.name == "xdr:absoluteAnchor" {
            let place = anchor.first("xdr:pos")
            let corner = Place.Corner(
                cell: CellPosition(row: 0, column: 0), x: points(place?["x"]), y: points(place?["y"])
            )
            return Place(start: corner, size: size)
        }
        guard let start = corner(anchor.first("xdr:from")) else { return nil }
        if anchor.name == "xdr:oneCellAnchor" { return Place(start: start, size: size) }
        return corner(anchor.first("xdr:to")).map { Place(start: start, size: .to($0)) }
    }

    private static func corner(_ xml: XMLElement?) -> Place.Corner? {
        guard let row = xml?.first("xdr:row").flatMap({ FileNumber.whole($0.text) }),
            (0..<CellPosition.rows).contains(row),
            let column = xml?.first("xdr:col").flatMap({ FileNumber.whole($0.text) }),
            (0..<CellPosition.columns).contains(column) else { return nil }
        return Place.Corner(
            cell: CellPosition(row: row, column: column), x: points(xml?.first("xdr:colOff")?.text),
            y: points(xml?.first("xdr:rowOff")?.text)
        )
    }

    static func xml(_ name: String, _ corner: Place.Corner) -> XMLElement {
        func child(_ name: String, _ text: String) -> XMLNode { .element(XMLElement(name, [], [.text(text)])) }
        return XMLElement(name, [], [
            child("xdr:col", "\(corner.cell.column)"), child("xdr:colOff", units(corner.x)),
            child("xdr:row", "\(corner.cell.row)"), child("xdr:rowOff", units(corner.y)),
        ])
    }
}

extension Workbook {
    /// Charts, pictures and everything else that lies over the cells of a sheet.
    public func objects(of id: Int) throws -> [SheetObject] {
        guard let (part, root) = try drawing(of: id) else { return [] }
        let links = try package.relationships(of: part)
        return try root.elements.enumerated().compactMap { index, anchor in
            guard SheetObject.anchors.contains(anchor.name), let place = SheetObject.place(anchor) else { return nil }
            let details = anchor.descendants("xdr:cNvPr").first
            if details?["hidden"] == "1" { return nil }
            return SheetObject(
                id: index, place: place, content: try content(of: anchor, links),
                explanation: details?["descr"] ?? details?["title"]
            )
        }
    }

    private func content(of anchor: XMLElement, _ links: Relationships) throws -> SheetObject.Content {
        if let id = anchor.first("xdr:pic")?.at("xdr:blipFill", "a:blip")?["r:embed"],
            let part = links[id]?.part, package.contains(part) { return .picture(part.path) }
        guard let id = anchor.at("xdr:graphicFrame", "a:graphic", "a:graphicData", "c:chart")?["r:id"] else {
            return .other(anchor.descendants("xdr:graphicFrame").isEmpty ? "Drawing" : "Chart")
        }
        guard let part = links[id]?.part, let xml = try package.xml(of: part),
            let chart = SheetChart(xml) else { return .other("Chart") }
        return .chart(chart)
    }

    /// The picture as it lies in the file.
    public func media(_ name: String) throws -> Data? { try package.data(of: PartName(name)) }

    /// The part with everything that lies over a sheet.
    func drawing(of id: Int) throws -> (part: PartName, root: XMLElement)? {
        guard let sheet = sheet(id), let owner = sheet.part, let link = sheet.root.first("drawing")?["r:id"],
            let part = try package.relationships(of: owner)[link]?.part,
            let root = try package.xml(of: part) else { return nil }
        return (part, root)
    }

    // MARK: Changing

    /// - Parameter place: the size stays when it does not depend on cells.
    public mutating func move(object: Int, of id: Int, to place: SheetObject.Place) throws {
        try demandUnprotected(id)
        try changeAnchor(object, of: id) { old in
            guard case .to(let end) = place.size else { return old }
            var anchor = old.removing("xdr:pos").removing("xdr:ext").removing("xdr:from").removing("xdr:to")
            anchor.name = "xdr:twoCellAnchor"
            anchor["editAs"] = "oneCell"
            let corners = [SheetObject.xml("xdr:from", place.start), SheetObject.xml("xdr:to", end)]
            anchor.children.insert(contentsOf: corners.map(XMLNode.element), at: 0)
            return anchor
        }
    }

    public mutating func delete(object: Int, of id: Int) throws {
        try demandUnprotected(id)
        guard let (part, root) = try drawing(of: id) else { return }
        var links = try package.relationships(of: part)
        // Pictures can be used twice, a chart belongs to one place.
        if root.elements.indices.contains(object),
            let link = root.elements[object].at("xdr:graphicFrame", "a:graphic", "a:graphicData", "c:chart")?["r:id"],
            let chart = links[link]?.part {
            links.remove(link)
            package.remove(chart)
            package.set(links, of: part)
        }
        try changeAnchor(object, of: id) { _ in nil }
    }

    func demandUnprotected(_ id: Int) throws(SheetProblem) {
        if sheet(id)?.isProtected == true { throw .protected }
    }

    private mutating func changeAnchor(
        _ object: Int, of id: Int, _ change: (XMLElement) throws -> XMLElement?
    ) throws {
        guard let (part, old) = try drawing(of: id) else { return }
        var root = old, number = -1
        root.children = try root.children.compactMap { child in
            guard case .element(let element) = child else { return child }
            number += 1
            return number == object ? try change(element).map(XMLNode.element) : child
        }
        package.set(root, for: part)
    }
}
