import OOXMLCore

/// The pages of a part of the file. All lengths in points.
public struct WordSection: Equatable, Sendable {
    public var width = 595.3
    public var height = 841.9
    public var top = 72.0
    public var bottom = 72.0
    public var left = 72.0
    public var right = 72.0
    /// From the edge of the paper.
    public var header = 35.4
    public var footer = 35.4
    /// The numbers of the headers and footers.
    public var margins: [WordMargin.Kind: Int] = [:]
    /// The first page has a header and a footer of its own.
    public var hasFirstPage = false
    /// The number of its first page. Nil: goes on counting.
    public var firstNumber: Int?
    /// Begins on the page where the section in front of it ends.
    public var isContinuous = false

    public init() {}

    public var textWidth: Double { max(72, width - left - right) }
    public var textHeight: Double { max(72, height - top - bottom) }

    init(_ setup: XMLElement?) {
        guard let setup else { return }
        func points(_ element: XMLElement?, _ name: String) -> Double? {
            element?[name].flatMap(Double.init).map { $0 / 20 }
        }
        let size = setup.first("w:pgSz"), edges = setup.first("w:pgMar")
        width = min(max(points(size, "w:w") ?? width, 72), 1584)
        height = min(max(points(size, "w:h") ?? height, 72), 1584)
        // A negative value means that the text stays there although the header needs more room.
        top = abs(points(edges, "w:top") ?? top)
        bottom = abs(points(edges, "w:bottom") ?? bottom)
        left = (points(edges, "w:left") ?? left) + (points(edges, "w:gutter") ?? 0)
        right = points(edges, "w:right") ?? right
        header = points(edges, "w:header") ?? header
        footer = points(edges, "w:footer") ?? footer
        hasFirstPage = setup.flag("w:titlePg", attribute: "w:val") == true
        firstNumber = setup.first("w:pgNumType")?["w:start"].flatMap(Int.init)
        isContinuous = setup.first("w:type")?["w:val"] == "continuous"
    }
}

/// A header or a footer.
public struct WordMargin: Identifiable, Equatable, Sendable {
    public enum Place: String, Codable, Sendable { case header, footer }
    public enum Pages: String, Codable, Sendable { case all = "default", first, even }

    public struct Kind: Hashable, Sendable {
        public let place: Place
        public let pages: Pages

        public init(_ place: Place, _ pages: Pages) {
            self.place = place
            self.pages = pages
        }
    }

    public let id: Int
    public let kind: Kind
    /// The first section that shows it.
    public let section: Int
    /// What people read in it. Empty when there is none yet.
    public let text: String
}
