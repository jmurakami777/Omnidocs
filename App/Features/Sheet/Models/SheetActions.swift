import FormulaCore
import SheetCore

/// What the buttons and menus of the screen do with the chosen cells.
extension SheetModel {
    /// Of the cell where typing goes.
    var look: CellLook {
        guard let shown else { return CellLook() }
        return shown.book.styles[look: shown.sheet.look(at: selection.active)]
    }

    // MARK: Look

    func format(_ change: LookChange) async {
        let range = selection.range, id = sheetID, height = measure.height
        await self.change("Format") { book in
            try book.change(look: change, in: [range], of: id)
            switch change {
            case .fontName, .fontSize, .wraps, .format, .plain: book.fit(rows: range.rows, of: id, height)
            default: break
            }
        }
    }

    func setLines(_ place: Workbook.LinePlace) async {
        let range = selection.range, id = sheetID
        await change("Borders") { try $0.setLines(place, in: [range], of: id) }
    }

    var isMerged: Bool { shown?.sheet.merges.contains { $0.overlap(selection.range) != nil } ?? false }

    func toggleMerge() async {
        let range = selection.range, id = sheetID, isMerged = isMerged
        await change(isMerged ? "Separate cells" : "Merge cells") { book in
            if isMerged { try book.separate([range], of: id) } else { try book.merge(range, of: id) }
        }
        if let shown { selection = SheetSelection(selection.active, in: shown.sheet) }
    }

    /// One digit more or less behind the point.
    func changeDecimals(by step: Int) async {
        let code = look.format.code
        guard let new = SheetNumberFormat.changed(code, decimals: step), new != code else { return }
        await format(.format(new))
    }

    // MARK: Content

    func clear(_ clearing: Workbook.Clearing = .content) async {
        let range = selection.range, id = sheetID, height = measure.height
        await change("Clear") { book in
            try book.clear(clearing, in: [range], of: id)
            book.fit(rows: range.rows, of: id, height)
        }
    }

    /// Goes on with the chosen cells into the cells beside them.
    func fill(to target: CellRange) async {
        let source = selection.range, id = sheetID
        guard await change("Fill", { try $0.fill(from: source, to: target, of: id) }) != nil else { return }
        if let shown { selection = SheetSelection(target, active: selection.active, in: shown.sheet) }
    }

    /// The first row or column of the area goes into all others.
    func fill(isDown: Bool) async {
        let range = selection.range, active = selection.active, id = sheetID
        let first = isDown
            ? CellRange(rows: range.rows.lowerBound...range.rows.lowerBound, columns: range.columns)
            : CellRange(rows: range.rows, columns: range.columns.lowerBound...range.columns.lowerBound)
        await change("Fill") { try $0.copy(first, to: range, of: id) }
        if let shown { selection = SheetSelection(range, active: active, in: shown.sheet) }
    }

    /// Writes a sum below or beside the numbers.
    func insertSum() {
        guard edit == nil, let shown else { return }
        guard let place = shown.book.placeForSum(of: selection.range, in: sheetID) else {
            beginEditing(with: "=SUM(")
            return
        }
        selection = SheetSelection(place.target, in: shown.sheet)
        beginEditing(with: "=SUM(" + CellReference(place.numbers).text + ")")
    }

    /// Tells why a formula keeps its old value.
    func explain(_ cell: CellPosition) async {
        let address = CellAddress(sheet: sheetID, cell: cell)
        if state?.circular.contains(address) == true {
            file.notice = "\(cell.name) needs its own value for its formula, so nothing can be calculated."
            return
        }
        let reason = switch await problem(at: cell) {
        case .function(let name): "OmniDocs does not know the function \(name)"
        case .otherFile: "The formula needs another file"
        case .array: "The formula is made for several cells at once"
        case .notUnderstood: "OmniDocs does not understand the formula"
        case nil: "The formula uses a cell with an old value"
        }
        file.notice = "\(cell.name): \(reason). So the cell keeps the value that was saved last."
    }

    // MARK: Copying

    /// - Returns: the text for other apps.
    func copy(isCut: Bool = false) async -> String? {
        // Together with what was typed a moment ago.
        guard await commit() else { return nil }
        await settle()
        let range = selection.range, id = sheetID
        guard let book else { return nil }
        clip = await file.attempt { try book.clip(range, of: id, isCut: isCut) } ?? nil
        return clip?.text
    }

    /// - Parameter text: from another app. Nil: what was copied here.
    func paste(_ text: String?, _ what: Pasting = .all) async {
        guard await commit() else { return }
        let target = selection.range, id = sheetID, height = measure.height, clip = text == nil ? clip : nil
        let area = await change("Paste") { book -> CellRange? in
            let area: CellRange? = if let text {
                try book.paste(texts: CSVReader.copied(text), at: target.start, of: id)
            } else {
                try clip.flatMap { try book.paste($0, what, at: target, of: id) }
            }
            if let area { book.fit(rows: area.rows, of: id, height) }
            return area
        }
        if let area = area ?? nil, let shown { selection = SheetSelection(area, in: shown.sheet) }
    }

    // MARK: Rows and columns

    func insert(_ axis: ReferenceChange.Axis, isAfter: Bool = false) async {
        let range = selection.range, id = sheetID, lines = axis == .rows ? range.rows : range.columns
        await change(axis == .rows ? "Insert rows" : "Insert columns") { book in
            let place = isAfter ? lines.upperBound + 1 : lines.lowerBound
            try book.insert(axis, at: place, count: lines.count, in: id)
        }
    }

    func delete(_ axis: ReferenceChange.Axis) async {
        let range = selection.range, id = sheetID, lines = axis == .rows ? range.rows : range.columns
        let done: Void? = await change(axis == .rows ? "Delete rows" : "Delete columns") { book in
            try book.delete(axis, at: lines.lowerBound, count: lines.count, in: id)
        }
        if done != nil, let shown { selection = SheetSelection(range.start, in: shown.sheet) }
    }

    /// All chosen columns or rows get the same size.
    /// - Parameter index: the one whose edge was moved.
    func resize(_ axis: ReferenceChange.Axis, _ index: Int, to size: Double) async {
        let id = sheetID, range = selection.range
        let isPart = axis == .rows
            ? range.isWholeRows && range.rows.contains(index) : range.isWholeColumns && range.columns.contains(index)
        let lines = isPart ? (axis == .rows ? range.rows : range.columns) : index...index
        await change(axis == .rows ? "Row height" : "Column width") { book in
            if axis == .rows {
                try book.setHeight(size, ofRows: lines, of: id)
            } else {
                try book.setWidth(size, ofColumns: lines, of: id)
            }
        }
    }

    /// Makes the chosen columns as wide as their longest text.
    func fitColumns(_ columns: ClosedRange<Int>) async {
        let id = sheetID, width = measure.width
        await change("Column width") { book in
            guard let sheet = book.sheet(id) else { return }
            var widest: [Int: Double] = [:], count = 0
            let used = CellRange(rows: 0...max(sheet.grid.extent.rows - 1, 0), columns: columns)
            let merges = sheet.merges
            sheet.grid.forEachCell(in: used) { position, cell in
                // More would take too long.
                guard count < 20_000, !cell.value.isEmpty else { return }
                count += 1
                let look = book.styles[look: cell.look]
                if look.wraps || merges.contains(where: { $0.contains(position) }) { return }
                let room = Double(look.indent) * SheetCellPlan.indent + 2 * Workbook.cellMargin + 4
                widest[position.column] = max(widest[position.column] ?? 0, width(book.shown(cell), look) + room)
            }
            for (column, width) in widest {
                try book.setWidth(min(width.rounded(.up), 400), ofColumns: column...column, of: id)
            }
        }
    }

    func hide(_ axis: ReferenceChange.Axis) async {
        let range = selection.range, id = sheetID
        await change(axis == .rows ? "Hide rows" : "Hide columns") { book in
            if axis == .rows {
                try book.setHeight(0, ofRows: range.rows, of: id)
            } else {
                try book.setWidth(0, ofColumns: range.columns, of: id)
            }
        }
    }

    /// Shows what is hidden between the chosen rows or columns.
    func unhide(_ axis: ReferenceChange.Axis) async {
        let range = selection.range, id = sheetID
        await change(axis == .rows ? "Show rows" : "Show columns") { book in
            try book.show(
                rows: axis == .rows ? range.rows : nil, columns: axis == .columns ? range.columns : nil, of: id
            )
        }
    }

    var isFrozen: Bool { (shown?.sheet.frozen).map { $0.rows > 0 || $0.columns > 0 } ?? false }

    /// Everything above and to the left of the active cell stays when somebody scrolls.
    func toggleFreeze() async {
        let id = sheetID, cell = selection.active, isFrozen = isFrozen
        if !isFrozen, cell.row == 0, cell.column == 0 {
            file.say("Choose the first cell that may move. All rows above it and all columns to its left will stay.")
            return
        }
        guard isFrozen || cell.row <= 100 && cell.column <= 100 else {
            file.say("At most 100 rows and columns can stay in their place.")
            return
        }
        await change(isFrozen ? "Unfreeze" : "Freeze") { book in
            try book.freeze(rows: isFrozen ? 0 : cell.row, columns: isFrozen ? 0 : cell.column, of: id)
        }
    }
}

// MARK: Lists

extension SheetModel {
    /// The chosen area, or the filled cells around the only chosen one.
    func listArea() async -> CellRange? {
        guard await commit() else { return nil }
        await settle()
        guard let book else { return nil }
        return selection.isOneCell ? await Self.area(book, selection.active, sheetID) : selection.range
    }

    /// A long list takes a moment.
    private nonisolated static func area(_ book: Workbook, _ cell: CellPosition, _ sheet: Int) async -> CellRange {
        book.area(around: cell, of: sheet)
    }

    func sort(_ range: CellRange, by keys: [Workbook.SortKey], hasTitles: Bool) async {
        let id = sheetID
        await change("Sort") { try $0.sort(range, by: keys, hasTitles: hasTitles, of: id) }
    }

    /// By the column of the active cell.
    func sort(isDescending: Bool) async {
        guard let area = await listArea(), let book else { return }
        let key = Workbook.SortKey(column: selection.active.column, isDescending: isDescending)
        await sort(area, by: [key], hasTitles: book.hasTitles(area, of: sheetID))
    }

    var hasFilter: Bool { shown?.filters.contains { $0.table == nil } ?? false }

    func toggleFilter() async {
        let id = sheetID
        if hasFilter {
            await change("Remove the filter") { try $0.endFilter(in: id) }
        } else if let area = await listArea() {
            await change("Filter") { try $0.startFilter(area, in: id) }
        }
    }

    /// The filter whose button stands in a cell.
    func filter(at cell: CellPosition) -> SheetFilter? {
        shown?.filters.first { $0.range.rows.lowerBound == cell.row && $0.range.columns.contains(cell.column) }
    }

    func setFilter(_ condition: SheetFilter.Condition?, column: Int, of filter: SheetFilter) async {
        let id = sheetID
        await change("Filter") { try $0.setFilter(condition, column: column, of: filter, in: id) }
    }
}

// MARK: Sheets

extension SheetModel {
    /// A text file has only one.
    var canHaveSheets: Bool { form == nil }

    func addSheet() async {
        let id = sheetID
        await change("New sheet", sheet: { $0 }) { $0.addSheet(after: id) }
    }

    func duplicateSheet(_ id: Int) async {
        await change("Duplicate sheet", sheet: { $0 }) { $0.duplicate(sheet: id) }
    }

    func rename(_ id: Int, to name: String) async {
        await change("Rename sheet") { try $0.rename(id, to: name.trimmingCharacters(in: .whitespaces)) }
    }

    func deleteSheet(_ id: Int) async {
        let shown = sheets.firstIndex { $0.id == id }.map { max(0, $0 - 1) }
        let next = id == sheetID ? shown.flatMap { sheets.filter { $0.id != id }[safe: $0]?.id } : sheetID
        await change("Delete sheet", sheet: { next }) { try $0.delete(sheet: id) }
        selections[id] = nil
    }

    func setVisible(_ isVisible: Bool, sheet id: Int) async {
        let next = isVisible ? id : id == sheetID ? sheets.first { $0.id != id }?.id : sheetID
        await change(isVisible ? "Show sheet" : "Hide sheet", sheet: { next }) { book in
            try book.setVisible(isVisible, sheet: id)
        }
    }

    /// - Parameter step: 1 to the right, -1 to the left. Hidden sheets are passed by.
    func moveSheet(_ id: Int, by step: Int) async {
        guard let book, let place = sheets.firstIndex(where: { $0.id == id }), sheets.indices.contains(place + step),
            let target = book.sheets.firstIndex(where: { $0.id == sheets[place + step].id }) else { return }
        await change("Move sheet") { $0.move(sheet: id, to: target) }
    }
}

// MARK: Charts and pictures

extension SheetModel {
    /// Makes a chart from the chosen cells and puts it beside them.
    func addChart(_ kind: SheetChart.Kind) async {
        guard let shown else { return }
        let id = sheetID, range = selection.range, columns = shown.columns, rows = shown.rows
        let object = await change("Chart") { book in
            let chart = try book.chart(kind, from: range, of: id)
            let area = range.count == 1 ? book.area(around: range.start, of: id) : range
            let left = columns.end(of: min(area.columns.upperBound, columns.count - 1)) + 12
            let top = rows.start(of: min(area.rows.lowerBound, rows.count - 1)) + 6
            let box = SheetBox(x: left, y: top, width: 360, height: 220)
            return try book.add(chart, to: id, at: SheetObject.Place(box, columns: columns, rows: rows))
        }
        if let object { self.object = object }
    }

    func changeChart(_ object: Int, to chart: SheetChart) async {
        let id = sheetID
        await change("Change the chart") { try $0.change(chart: object, of: id, to: chart) }
    }

    func moveObject(_ object: Int, to box: SheetBox) async {
        guard let shown else { return }
        let id = sheetID, place = SheetObject.Place(box, columns: shown.columns, rows: shown.rows)
        await change("Move") { try $0.move(object: object, of: id, to: place) }
    }

    func deleteObject(_ object: Int) async {
        let id = sheetID
        self.object = nil
        await change("Delete") { try $0.delete(object: object, of: id) }
    }

    func chart(_ object: Int) -> SheetChart? {
        guard case .chart(let chart) = shown?.objects.first(where: { $0.id == object })?.content else { return nil }
        return chart
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
