import Foundation
import FormulaCore
import OOXMLCore

/// Changes that move cells, or the names of sheets. Everything in the file that names cells goes along.
extension Workbook {
    // MARK: Rows and columns

    /// - Parameter place: the new rows or columns stand in front of it.
    public mutating func insert(_ axis: ReferenceChange.Axis, at place: Int, count: Int, in id: Int) throws {
        guard let index = index(of: id), count > 0 else { return }
        let extent = sheets[index].grid.extent
        let isFull = axis == .rows
            ? extent.rows > place && extent.rows + count > CellPosition.rows
            : extent.columns > place && extent.columns + count > CellPosition.columns
        guard !isFull else { throw SheetProblem.noRoom }
        try demandMovable(axis, at: place, count: count, isInserting: true, in: sheets[index])
        let name = sheets[index].name
        if axis == .rows {
            sheets[index].grid.shiftRows(at: place, by: count)
        } else {
            sheets[index].grid.shiftColumns(at: place, by: count)
            sheets[index].moveColumns(at: place, by: count)
        }
        if place > 0 { takeLooks(axis, from: place - 1, to: place..<place + count, sheet: index) }
        try moveNames(by: .inserted(axis, at: place, count: count, sheet: name))
    }

    public mutating func delete(_ axis: ReferenceChange.Axis, at place: Int, count: Int, in id: Int) throws {
        guard let index = index(of: id), count > 0 else { return }
        try demandMovable(axis, at: place, count: count, isInserting: false, in: sheets[index])
        let name = sheets[index].name
        if axis == .rows {
            sheets[index].grid.shiftRows(at: place, by: -count)
        } else {
            sheets[index].grid.shiftColumns(at: place, by: -count)
            sheets[index].moveColumns(at: place, by: -count)
        }
        try moveNames(by: .deleted(axis, at: place, count: count, sheet: name))
    }

    private func demandMovable(
        _ axis: ReferenceChange.Axis, at place: Int, count: Int, isInserting: Bool, in sheet: Sheet
    ) throws(SheetProblem) {
        guard !sheet.isProtected else { throw .protected }
        func part(_ range: CellRange) -> ClosedRange<Int> { axis == .rows ? range.rows : range.columns }
        let last = place + count - 1
        for pivot in sheet.pivots where part(pivot).upperBound >= place { throw .pivotInTheWay }
        for array in sheet.arrays {
            let lines = part(array)
            if isInserting ? lines.contains(place) && lines.lowerBound < place
                : lines.overlaps(place...last) && !(place <= lines.lowerBound && lines.upperBound <= last) {
                throw .partOfArray
            }
        }
        for table in sheet.tables {
            let lines = part(table.range), isInside = isInserting
                ? lines.contains(place) && lines.lowerBound < place : lines.overlaps(place...last)
            guard isInside else { continue }
            // Rows between the titles and the totals can come and go.
            let body = table.body.rows
            let isAllowed = axis == .rows && (isInserting || body.contains(place) && body.contains(last)
                && body.count > count)
            guard isAllowed else { throw .tableInTheWay }
        }
    }

    /// New rows and columns look like those in front of them.
    private mutating func takeLooks(
        _ axis: ReferenceChange.Axis, from line: Int, to new: Range<Int>, sheet index: Int
    ) {
        if axis == .rows {
            guard var row = sheets[index].grid[row: line] else { return }
            row.cells = row.cells.filter { $0.look > 0 }.map { Cell(column: $0.column, look: $0.look) }
            row[attribute: "hidden"] = nil
            for number in new { sheets[index].grid.changeRow(number) { $0 = row } }
            return
        }
        var looks: [(row: Int, look: Int)] = []
        sheets[index].grid.forEachRow { number, row in
            if let look = row[line]?.look, look > 0 { looks.append((number, look)) }
        }
        for (row, look) in looks {
            for column in new {
                let cell = CellPosition(row: row, column: column)
                sheets[index].grid.change(cell) { $0 = Cell(column: column, look: look) }
            }
        }
    }

    // MARK: Sheets

    public mutating func rename(_ id: Int, to name: String) throws {
        guard let index = index(of: id), sheets[index].name != name else { return }
        try demandFree(name, except: id)
        let old = sheets[index].name
        sheets[index].name = name
        try moveNames(by: .renamed(sheet: old, to: name))
    }

    private func demandFree(_ name: String, except id: Int?) throws(SheetProblem) {
        guard SheetName.free(name, among: []) == name else { throw .sheetName }
        guard !sheets.contains(where: { $0.id != id && $0.name.isSheet(name) }) else { throw .sheetNameTaken }
    }

    /// - Returns: the number of the new sheet.
    @discardableResult
    public mutating func addSheet(named wanted: String = "Sheet1", after id: Int? = nil) -> Int {
        let place = id.flatMap(index).map { $0 + 1 } ?? sheets.count
        lastID += 1
        let name = Self.freeName(wanted, among: sheets.map(\.name))
        sheets.insert(Sheet(id: lastID, name: name), at: place)
        return lastID
    }

    /// "Sheet1" becomes "Sheet2", and not "Sheet1 (2)".
    private static func freeName(_ wanted: String, among names: [String]) -> String {
        let start = String(wanted.reversed().drop { $0.isNumber }.reversed()), hasNumber = start != wanted
        guard hasNumber, names.contains(where: { $0.isSheet(wanted) }) else {
            return SheetName.free(wanted, among: names)
        }
        for number in 1...(names.count + 1) where !names.contains(where: { $0.isSheet(start + "\(number)") }) {
            return SheetName.free(start + "\(number)", among: names)
        }
        return SheetName.free(wanted, among: names)
    }

    public mutating func delete(sheet id: Int) throws {
        guard let index = index(of: id) else { return }
        guard sheets.contains(where: { $0.id != id && $0.visibility == .visible }) else { throw SheetProblem.lastSheet }
        let sheet = sheets.remove(at: index), name = sheet.name
        // Writing the file takes care of sheets that were in it before.
        if written[id] == nil, let part = sheet.part { try Self.remove(part, from: &package) }
        names.removeAll { $0.sheet == id }
        if active == id { active = nil }
        try moveNames(by: .removed(sheet: name))
    }

    public mutating func setVisible(_ isVisible: Bool, sheet id: Int) throws {
        guard let index = index(of: id) else { return }
        let hasOther = sheets.contains { $0.id != id && $0.visibility == .visible }
        guard isVisible || hasOther else { throw SheetProblem.lastSheet }
        sheets[index].visibility = isVisible ? .visible : .hidden
    }

    /// - Parameter place: where it stands afterwards.
    public mutating func move(sheet id: Int, to place: Int) {
        guard let index = index(of: id) else { return }
        let sheet = sheets.remove(at: index)
        sheets.insert(sheet, at: min(max(place, 0), sheets.count))
    }

    /// The cells with their looks. Charts, pictures, tables and comments stay with the first one.
    @discardableResult
    public mutating func duplicate(sheet id: Int) -> Int? {
        guard let index = index(of: id), sheets[index].kind == .cells else { return nil }
        let old = sheets[index]
        lastID += 1
        let name = SheetName.free(old.name, among: sheets.map(\.name))
        var new = Sheet(id: lastID, name: name, grid: old.grid, root: old.root.withoutLinks)
        new.arrays = old.arrays
        for own in names where own.sheet == id {
            var copy = own
            copy.sheet = lastID
            copy.text = FormulaText.changed(own.text, in: old.name, by: .renamed(sheet: old.name, to: name))
            names.append(copy)
        }
        // Formulas that name their own sheet mean the copy from now on.
        new.changeFormulas(by: .renamed(sheet: old.name, to: name))
        sheets.insert(new, at: index + 1)
        return lastID
    }

    // MARK: Everything that names cells

    mutating func moveNames(by change: ReferenceChange) throws {
        let changed: String? = switch change {
        case .inserted(_, _, _, let sheet), .deleted(_, _, _, let sheet): sheet
        default: nil
        }
        for index in sheets.indices {
            let isChanged = changed.map { sheets[index].name.isSheet($0) } == true
            let name = sheets[index].name
            sheets[index].changeFormulas(by: change)
            if var root = sheets[index].root.moved(by: change, in: name, movesAreas: isChanged) {
                if isChanged { root = root.movedFilter(from: sheets[index].root, by: change, in: name) }
                if root != sheets[index].root { sheets[index].root = root }
            }
            if isChanged { sheets[index].moveAreas(by: change) }
            try moveParts(of: sheets[index], by: change, isChanged: isChanged)
        }
        names = names.compactMap { old in
            var new = old
            new.text = FormulaText.changed(old.text, in: "", by: change)
            return old.isInternal && new.text != old.text && new.text.contains("#REF!") ? nil : new
        }
        try movePivotSources(by: change)
    }

    private mutating func moveParts(of sheet: Sheet, by change: ReferenceChange, isChanged: Bool) throws {
        guard let part = sheet.part else { return }
        let links = try package.relationships(of: part), name = sheet.name
        for table in links.all("table").compactMap(\.part) {
            try self.change(table) { $0.moved(by: change, in: name, movesAreas: isChanged) }
        }
        for drawing in links.all("drawing").compactMap(\.part) {
            for chart in try package.relationships(of: drawing).all("chart").compactMap(\.part) {
                try self.change(chart) { $0.moved(by: change, in: name, movesAreas: false) }
            }
            if isChanged { try self.change(drawing) { MovedDrawing.anchors($0, by: change, in: name) } }
        }
        guard isChanged else { return }
        for kind in ["comments", "threadedComment"] {
            for comments in links.all(kind).compactMap(\.part) {
                try self.change(comments) { root in
                    // An empty list is allowed, a missing one is not.
                    root.moved(by: change, in: name, movesAreas: true) ?? root.withoutComments
                }
            }
        }
        for boxes in links.all("vmlDrawing").compactMap(\.part) {
            // Old programs write them in a way that is no XML.
            try? self.change(boxes) { MovedDrawing.boxes($0, by: change, in: name) }
        }
    }

    private mutating func change(_ part: PartName, _ change: (XMLElement) -> XMLElement?) throws {
        guard let old = try package.xml(of: part), let new = change(old), new != old else { return }
        package.set(new, for: part)
    }

    /// A pivot table on another sheet can take its numbers from here.
    private mutating func movePivotSources(by change: ReferenceChange) throws {
        for link in try package.relationships(of: main).all("pivotCacheDefinition") {
            guard let part = link.part else { continue }
            try self.change(part) { root in
                guard let cache = root.first("cacheSource"), var source = cache.first("worksheetSource"),
                    let sheet = source["sheet"], let area = source["ref"].flatMap({ CellRange($0) }) else { return nil }
                let text = CellReference(area, sheet: sheet).text
                guard let new = CellReference(FormulaText.changed(text, in: "", by: change)) else { return nil }
                source["sheet"] = new.sheet
                source["ref"] = new.range.name
                return root.setting(cache.setting(source))
            }
        }
    }
}

extension Sheet {
    fileprivate mutating func moveAreas(by change: ReferenceChange) {
        arrays = arrays.compactMap { FormulaText.changed($0, in: name, by: change) }
        pivots = pivots.compactMap { FormulaText.changed($0, in: name, by: change) }
        tables = tables.map { old in
            var new = old
            new.range = FormulaText.changed(old.range, in: name, by: change) ?? old.range
            return new
        }
        var moved: [CellPosition: SheetComment] = [:]
        for (cell, comment) in comments {
            guard let new = FormulaText.changed(CellRange(cell), in: name, by: change) else { continue }
            moved[new.start] = comment
        }
        comments = moved
    }

    mutating func changeFormulas(by change: ReferenceChange) {
        var changed: [(CellPosition, CellFormula)] = []
        grid.forEachRow { number, row in
            for cell in row.cells {
                guard let old = cell.formula else { continue }
                let text = FormulaText.changed(old.text, in: name, by: change)
                let area = old.array.flatMap { FormulaText.changed($0, in: name, by: change) } ?? old.array
                guard text != old.text || area != old.array else { continue }
                let new = CellFormula(text, array: area, attributes: old.attributes)
                changed.append((CellPosition(row: number, column: cell.column), new))
            }
        }
        for (cell, formula) in changed { grid.change(cell) { $0.formula = formula } }
    }

    /// Widths and looks of columns.
    fileprivate mutating func moveColumns(at place: Int, by count: Int) {
        guard let columns = root.first("cols")?.all("col"), !columns.isEmpty else { return }
        let change: ReferenceChange = count > 0
            ? .inserted(.columns, at: place, count: count, sheet: name)
            : .deleted(.columns, at: place, count: -count, sheet: name)
        // New columns are as wide as the one in front.
        let new = columns.compactMap { column -> XMLElement? in
            guard let first = column["min"].flatMap({ Int($0) }), var last = column["max"].flatMap({ Int($0) }),
                first <= last else { return nil }
            let endsHere = count > 0 && last == place
            let area = CellRange(rows: 0...CellPosition.rows - 1, columns: first - 1...last - 1)
            guard let moved = FormulaText.changed(area, in: name, by: change) else { return nil }
            last = min(moved.columns.upperBound + 1 + (endsHere ? count : 0), CellPosition.columns)
            var element = column
            (element["min"], element["max"]) = ("\(moved.columns.lowerBound + 1)", "\(last)")
            return element
        }
        if new.isEmpty { root = root.removing("cols") } else { set(XMLElement("cols", [:], new)) }
    }
}

extension XMLElement {
    /// A filter counts its columns from its own first one.
    fileprivate func movedFilter(from old: XMLElement, by change: ReferenceChange, in sheet: String) -> XMLElement {
        guard let filter = first("autoFilter"), let before = old.first("autoFilter")?["ref"].flatMap({ CellRange($0) }),
            let after = filter["ref"].flatMap({ CellRange($0) }) else { return self }
        var new = filter
        new.children = filter.children.compactMap { child in
            guard case .element(var column) = child, column.name == "filterColumn",
                let number = column["colId"].flatMap({ Int($0) }) else { return child }
            let cell = CellPosition(row: before.rows.lowerBound, column: before.columns.lowerBound + number)
            guard let moved = FormulaText.changed(CellRange(cell), in: sheet, by: change) else { return nil }
            column["colId"] = "\(moved.columns.lowerBound - after.columns.lowerBound)"
            return .element(column)
        }
        return setting(new)
    }

    /// For the comments of a sheet.
    fileprivate var withoutComments: XMLElement {
        guard var list = first("commentList") else { return self }
        list.children = []
        return setting(list)
    }

    /// Without everything that needs another part of the file.
    fileprivate var withoutLinks: XMLElement {
        let names: Set<String> = [
            "drawing", "legacyDrawing", "legacyDrawingHF", "drawingHF", "picture", "oleObjects", "controls",
            "tableParts", "pageSetup", "customSheetViews", "webPublishItems", "customProperties",
        ]
        var new = self
        new.children = children.compactMap { child in
            guard case .element(var element) = child else { return child }
            if names.contains(element.name) { return nil }
            if element.name == "hyperlinks" {
                element.children.removeAll { if case .element(let link) = $0 { link["r:id"] != nil } else { true } }
                if element.children.isEmpty { return nil }
            }
            if element.name == "sheetViews" {
                element.children = element.children.map { child in
                    guard case .element(var view) = child else { return child }
                    view["tabSelected"] = nil
                    return .element(view)
                }
            }
            return .element(element)
        }
        return new
    }
}
