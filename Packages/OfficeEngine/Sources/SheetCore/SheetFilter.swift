import FormulaCore
import OOXMLCore

/// Which rows of a list are shown.
public struct SheetFilter: Hashable, Sendable {
    public enum Condition: Hashable, Sendable {
        public enum Sign: String, CaseIterable, Sendable {
            case equal, notEqual, greaterThan, greaterThanOrEqual, lessThan, lessThanOrEqual

            var text: String {
                switch self {
                case .equal: "="
                case .notEqual: "<>"
                case .greaterThan: ">"
                case .greaterThanOrEqual: ">="
                case .lessThan: "<"
                case .lessThanOrEqual: "<="
                }
            }
        }

        public struct Test: Hashable, Sendable {
            public var sign: Sign
            /// A text can have the signs * and ? for any other signs.
            public var value: String

            public init(_ sign: Sign, _ value: String) {
                self.sign = sign
                self.value = value
            }
        }

        /// Only cells that show one of these texts.
        case texts(Set<String>, blanks: Bool)
        case tests([Test], needsAll: Bool)
        /// By color, the ten largest, by month, and more. The app cannot apply them again.
        case other
    }

    /// With the titles in the first row.
    public internal(set) var range: CellRange
    /// By the number of the column in the sheet.
    public internal(set) var conditions: [Int: Condition]
    /// Nil: of the sheet itself.
    public let table: String?

    init?(_ xml: XMLElement, table: String? = nil) {
        guard let range = xml["ref"].flatMap({ CellRange($0) }) else { return nil }
        self.range = range
        self.table = table
        conditions = [:]
        for column in xml.all("filterColumn") {
            guard let number = column.whole("colId"),
                (0..<range.columns.count).contains(number) else { continue }
            conditions[range.columns.lowerBound + number] = Self.condition(column)
        }
    }

    private static func condition(_ column: XMLElement) -> Condition {
        if let filters = column.first("filters"), filters.first("dateGroupItem") == nil {
            let texts = filters.all("filter").compactMap { $0["val"] }
            return .texts(Set(texts), blanks: ["1", "true"].contains(filters["blank"]))
        }
        guard let custom = column.first("customFilters") else { return .other }
        let tests = custom.all("customFilter").map { filter in
            let sign = filter["operator"].flatMap(Condition.Sign.init(rawValue:)) ?? .equal
            return Condition.Test(sign, filter["val"] ?? "")
        }
        return .tests(tests, needsAll: ["1", "true"].contains(custom["and"]))
    }

    static func xml(_ condition: Condition, column: Int) -> XMLElement? {
        let content: XMLElement
        switch condition {
        case .texts(let texts, let blanks):
            content = XMLElement("filters", ["blank": blanks ? "1" : nil], texts.sorted().map { text in
                XMLElement("filter", ["val": text])
            })
        case .tests(let tests, let needsAll):
            content = XMLElement("customFilters", ["and": needsAll ? "1" : nil], tests.prefix(2).map { test in
                XMLElement("customFilter", [
                    "operator": test.sign == .equal ? nil : test.sign.rawValue, "val": test.value,
                ])
            })
        case .other: return nil
        }
        return XMLElement("filterColumn", ["colId": "\(column)"], [content])
    }
}

extension Sheet {
    /// The list of the sheet itself, and one for each table.
    public var filters: [SheetFilter] {
        let own = root.first("autoFilter").flatMap { SheetFilter($0) }
        return tables.compactMap { table in table.filter.flatMap { SheetFilter($0, table: table.name) } }
            + (own.map { [$0] } ?? [])
    }
}

extension Workbook {
    /// The texts of a column to choose from, in their order.
    public func filterTexts(column: Int, of filter: SheetFilter, in id: Int) -> (texts: [String], hasBlanks: Bool) {
        guard let sheet = sheet(id) else { return ([], false) }
        var found: [String: CellValue] = [:], count = 0
        let rows = Self.body(of: filter, in: sheet)
        sheet.grid.forEachCell(in: CellRange(rows: rows, columns: column...column)) { _, cell in
            let text = shown(cell)
            if text.isEmpty { return }
            count += 1
            if found[text] == nil { found[text] = cell.value }
        }
        let texts = found.sorted { one, other in
            let order = one.value.compared(to: other.value) ?? 0
            return order == 0 ? one.key < other.key : order < 0
        }
        return (texts.map(\.key), count < rows.count)
    }

    /// What a cell shows, without the signs that only fill it.
    public func shown(_ cell: Cell) -> String {
        styles[look: cell.look].format.text(cell.value, date1904: date1904) ?? cell.value.text
    }

    private static func body(of filter: SheetFilter, in sheet: Sheet) -> ClosedRange<Int> {
        let table = sheet.tables.first { $0.name == filter.table }
        let rows = table?.body.rows ?? filter.range.rows.lowerBound + 1...max(
            filter.range.rows.lowerBound + 1, filter.range.rows.upperBound
        )
        return rows
    }

    /// Puts the buttons above a list.
    public mutating func startFilter(_ range: CellRange, in id: Int) throws {
        try change(id) { sheet in
            guard !sheet.isProtected else { throw SheetProblem.protected }
            guard !sheet.tables.contains(where: { $0.range.overlap(range) != nil }) else {
                throw SheetProblem.tableInTheWay
            }
            sheet.set(XMLElement("autoFilter", ["ref": range.name]))
        }
    }

    /// Shows everything again, and takes the buttons away.
    public mutating func endFilter(in id: Int) throws {
        guard let filter = sheet(id)?.filters.first(where: { $0.table == nil }) else { return }
        try change(id) { sheet in
            guard !sheet.isProtected else { throw SheetProblem.protected }
            sheet.showRows(filter.range.rows)
            sheet.root = sheet.root.removing("autoFilter").removing("sortState")
        }
    }

    /// - Parameter condition: nil shows all rows of this column.
    public mutating func setFilter(
        _ condition: SheetFilter.Condition?, column: Int, of filter: SheetFilter, in id: Int
    ) throws {
        guard let index = index(of: id) else { return }
        guard !sheets[index].isProtected else { throw SheetProblem.protected }
        var filter = filter
        filter.conditions[column] = condition
        guard !filter.conditions.values.contains(.other) else { throw SheetProblem.otherFilter }
        let columns = filter.conditions.sorted { $0.key < $1.key }.compactMap { column, condition in
            SheetFilter.xml(condition, column: column - filter.range.columns.lowerBound)
        }
        let element = XMLElement("autoFilter", ["ref": filter.range.name], columns)
        if let place = sheets[index].tables.firstIndex(where: { $0.name == filter.table }) {
            let part = sheets[index].tables[place].part
            guard let xml = try package.xml(of: part) else { return }
            package.set(xml.setting(element, order: ["autoFilter", "sortState", "tableColumns"]), for: part)
            sheets[index].tables[place].filter = element
        } else {
            sheets[index].set(element)
        }
        apply(filter, sheet: index)
    }

    private mutating func apply(_ filter: SheetFilter, sheet index: Int) {
        let sheet = sheets[index]
        let tests = filter.conditions.compactMap { column, condition in
            Self.test(condition).map { (column: column, isShown: $0) }
        }
        for number in Self.body(of: filter, in: sheet) {
            let row = sheet.grid[row: number]
            let isShown = tests.allSatisfy { test in
                let cell = row?[test.column]
                return test.isShown(cell?.value ?? .empty, cell.map(shown) ?? "")
            }
            guard isShown == sheet.isHidden(row: number) else { continue }
            sheets[index].grid.changeRow(number) { $0[attribute: "hidden"] = isShown ? nil : "1" }
        }
    }

    /// - Returns: gets the value and what the cell shows.
    private static func test(_ condition: SheetFilter.Condition) -> ((CellValue, String) -> Bool)? {
        switch condition {
        case .other: return nil
        case .texts(let texts, let blanks):
            let wanted = Set(texts.map(\.folded))
            return { _, text in text.isEmpty ? blanks : wanted.contains(text.folded) }
        case .tests(let tests, let needsAll):
            let criteria = tests.map { Criterion(.text($0.sign.text + $0.value)) }
            return { value, _ in
                needsAll ? criteria.allSatisfy { $0.matches(value) } : criteria.contains { $0.matches(value) }
            }
        }
    }
}
