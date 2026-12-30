import FormulaCore
import OOXMLCore

/// One sheet of a workbook.
public struct Sheet: Identifiable, Sendable {
    public enum Kind: Sendable {
        case cells
        /// A chart that fills the whole sheet, or something even older.
        case other
    }

    public enum Visibility: String, Sendable { case visible, hidden, veryHidden }

    /// Formulas find a sheet by this number, wherever it stands.
    public let id: Int
    public internal(set) var name: String
    public internal(set) var visibility = Visibility.visible
    public let kind: Kind
    public internal(set) var grid: CellGrid { didSet { cellStamp = Stamp.next() } }
    /// The whole part without its rows.
    var root: XMLElement { didSet { rootStamp = Stamp.next() } }
    /// Nil: a new sheet that is not in the file yet.
    var part: PartName?
    /// How the list of sheets names it.
    var attributes: [XMLAttribute]
    public internal(set) var tables: [SheetTable] = []
    /// Areas that belong to one formula. Nobody can change only a part of them.
    var arrays: [CellRange] = []
    var pivots: [CellRange] = []
    /// By the cell they belong to.
    public internal(set) var comments: [CellPosition: SheetComment] = [:]

    private(set) var cellStamp = 0
    private(set) var rootStamp = 0

    static let order = [
        "sheetPr", "dimension", "sheetViews", "sheetFormatPr", "cols", "sheetData", "sheetCalcPr", "sheetProtection",
        "protectedRanges", "scenarios", "autoFilter", "sortState", "dataConsolidate", "customSheetViews", "mergeCells",
        "phoneticPr", "conditionalFormatting", "dataValidations", "hyperlinks", "printOptions", "pageMargins",
        "pageSetup", "headerFooter", "rowBreaks", "colBreaks", "customProperties", "cellWatches", "ignoredErrors",
        "smartTags", "drawing", "legacyDrawing", "legacyDrawingHF", "drawingHF", "picture", "oleObjects", "controls",
        "webPublishItems", "tableParts", "extLst",
    ]

    init(
        id: Int, name: String, kind: Kind = .cells, grid: CellGrid = CellGrid(), root: XMLElement? = nil,
        part: PartName? = nil, attributes: [XMLAttribute] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.grid = grid
        self.root = root ?? XMLElement("worksheet", [
            "xmlns": Workbook.namespace, "xmlns:r": Workbook.relationshipNamespace,
        ], [XMLElement("sheetData")])
        self.part = part
        self.attributes = attributes
    }

    /// Whether the part in the file would be written the same way.
    func isSame(as other: Sheet) -> Bool { cellStamp == other.cellStamp && rootStamp == other.rootStamp }

    mutating func set(_ element: XMLElement) { root = root.setting(element, order: Self.order) }

    // MARK: Areas

    /// Cells that are shown as one.
    public internal(set) var merges: [CellRange] {
        get { root.first("mergeCells")?.all("mergeCell").compactMap { $0["ref"].flatMap(CellRange.init) } ?? [] }
        set {
            guard !newValue.isEmpty else {
                root = root.removing("mergeCells")
                return
            }
            let cells = newValue.map { XMLElement("mergeCell", ["ref": $0.name]) }
            set(XMLElement("mergeCells", ["count": "\(cells.count)"], cells))
        }
    }

    /// The rows above and the columns to the left that stay when somebody scrolls.
    public internal(set) var frozen: (rows: Int, columns: Int) {
        get {
            let pane = root.at("sheetViews", "sheetView", "pane")
            guard let pane, pane["state"]?.hasPrefix("frozen") == true else { return (0, 0) }
            func count(_ name: String) -> Int {
                Int(min(max(pane[name].flatMap { Double($0) } ?? 0, 0), 100))
            }
            return (count("ySplit"), count("xSplit"))
        }
        set {
            let (rows, columns) = newValue
            changeView { view in
                var view = view.removing("pane").removing("selection")
                guard rows > 0 || columns > 0 else { return view }
                let pane = rows > 0 && columns > 0 ? "bottomRight" : rows > 0 ? "bottomLeft" : "topRight"
                view = view.setting(XMLElement("pane", [
                    "xSplit": columns > 0 ? "\(columns)" : nil, "ySplit": rows > 0 ? "\(rows)" : nil,
                    "topLeftCell": CellPosition(row: rows, column: columns).name, "activePane": pane, "state": "frozen",
                ]), order: ["pane", "selection", "pivotSelection", "extLst"])
                let selection = XMLElement("selection", ["pane": pane])
                return view.setting(selection, order: ["selection", "pivotSelection", "extLst"])
            }
        }
    }

    public var hidesGridLines: Bool { root.at("sheetViews", "sheetView")?["showGridLines"] == "0" }
    public var isRightToLeft: Bool { root.at("sheetViews", "sheetView")?["rightToLeft"] == "1" }
    public var tabColor: SheetColor? { SheetColor(root.at("sheetPr", "tabColor")) }
    /// Its cells must not be changed.
    public var isProtected: Bool { ["1", "true"].contains(root.first("sheetProtection")?["sheet"]) }

    mutating func changeView(_ change: (XMLElement) -> XMLElement) {
        let views = root.first("sheetViews") ?? XMLElement("sheetViews")
        let view = views.first("sheetView") ?? XMLElement("sheetView", ["workbookViewId": "0"])
        set(views.setting(change(view)))
    }

    /// What this app does not show, in words for the user.
    public var notShown: [String] {
        let names = [
            ("conditionalFormatting", "Colors that depend on values"),
            ("dataValidations", "Rules for what may be typed"),
            ("oleObjects", "Embedded objects"), ("controls", "Buttons and other controls"),
            ("picture", "The background picture"),
        ]
        return names.filter { root.first($0.0) != nil }.map(\.1)
    }
}

/// An area with titles that formulas can name.
public struct SheetTable: Hashable, Sendable {
    public internal(set) var name: String
    public internal(set) var range: CellRange
    public internal(set) var columns: [String]
    public let hasTitles: Bool
    public let hasTotals: Bool
    var filter: XMLElement?
    let part: PartName

    init?(_ xml: XMLElement, part: PartName) {
        let range = xml["ref"].flatMap { CellRange($0) }
        guard let name = xml["displayName"] ?? xml["name"], let range else { return nil }
        self.name = name
        self.range = range
        self.part = part
        let titles = xml.first("tableColumns")?.all("tableColumn") ?? []
        columns = titles.map { SharedTexts.unescaped($0["name"] ?? "") }
        hasTitles = xml["headerRowCount"] != "0"
        hasTotals = (xml["totalsRowCount"] ?? "0") != "0"
        filter = xml.first("autoFilter")
    }

    /// The rows between the titles and the totals.
    public var body: CellRange {
        let first = range.rows.lowerBound + (hasTitles ? 1 : 0), last = range.rows.upperBound - (hasTotals ? 1 : 0)
        return CellRange(rows: first...max(first, last), columns: range.columns)
    }

    /// - Parameter part: what stands in the brackets, such as "Price", "[#This Row],[Price]" or "#All".
    func area(_ part: String, row: Int) -> CellRange? {
        let isThisRow = part.hasPrefix("@"), part = isThisRow ? String(part.dropFirst()) : part
        var rows = isThisRow ? [row...row] : [], named: [Int] = []
        let pieces = part.contains("[") ? part.matches(of: /\[((?:'.|[^\[\]'])*)\]/).map { String($0.1) } : [part]
        for piece in pieces where !piece.isEmpty {
            switch piece.lowercased() {
            case "#all": rows.append(range.rows)
            case "#data": rows.append(body.rows)
            case "#this row": rows.append(row...row)
            case "#headers" where hasTitles: rows.append(range.rows.lowerBound...range.rows.lowerBound)
            case "#totals" where hasTotals: rows.append(range.rows.upperBound...range.rows.upperBound)
            default:
                let name = piece.replacing(/'(.)/) { String($0.1) }.lowercased()
                guard let column = columns.firstIndex(where: { $0.lowercased() == name }) else { return nil }
                named.append(range.columns.lowerBound + column)
            }
        }
        let first = rows.map(\.lowerBound).min() ?? body.rows.lowerBound
        let last = rows.map(\.upperBound).max() ?? body.rows.upperBound
        guard range.rows.contains(first), range.rows.contains(last) else { return nil }
        let columns = named.min().flatMap { low in named.max().map { low...$0 } } ?? range.columns
        return CellRange(rows: first...last, columns: columns)
    }
}

/// What somebody has noted to a cell.
public struct SheetComment: Hashable, Sendable {
    public let author: String
    public let text: String
}
