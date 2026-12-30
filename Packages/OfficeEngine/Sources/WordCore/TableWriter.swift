import OOXMLCore

/// Tables. Word writes a cell that reaches over several rows once in each row, so a row can need another form
/// although nobody has touched it.
extension WordWriter {
    private static let rowOrder = [
        "w:cnfStyle", "w:divId", "w:gridBefore", "w:gridAfter", "w:wBefore", "w:wAfter", "w:cantSplit", "w:trHeight",
        "w:tblHeader", "w:tblCellSpacing", "w:jc", "w:hidden", "w:ins", "w:del", "w:trPrChange",
    ]
    private static let cellOrder = [
        "w:cnfStyle", "w:tcW", "w:gridSpan", "w:hMerge", "w:vMerge", "w:tcBorders", "w:shd", "w:noWrap", "w:tcMar",
        "w:textDirection", "w:tcFitText", "w:vAlign", "w:hideMark", "w:headers", "w:cellIns", "w:cellDel",
        "w:cellMerge", "w:tcPrChange",
    ]
    private static let tableOrder = [
        "w:tblStyle", "w:tblpPr", "w:tblOverlap", "w:bidiVisual", "w:tblStyleRowBandSize", "w:tblStyleColBandSize",
        "w:tblW", "w:jc", "w:tblCellSpacing", "w:tblInd", "w:tblBorders", "w:shd", "w:tblLayout", "w:tblCellMar",
        "w:tblLook", "w:tblCaption", "w:tblDescription", "w:tblPrChange",
    ]

    /// Where one cell of a row stands.
    private struct Slot {
        /// Nil: the cell above goes on here.
        let cell: WordCell?
        let columns: Range<Int>
        /// How many more rows the cell reaches into.
        var rowsBelow = 0
    }

    mutating func table(_ table: WordTable) -> XMLElement {
        let original = table.source.map { sources.blocks[$0].element }, isFirst = takes(table.source)
        let rows = slots(of: table)
        let count = rows.joined().map(\.columns.upperBound).max() ?? 1
        let grid = TableWidths(
            original?.first("w:tblGrid")?.all("w:gridCol").map { WordLength.points($0["w:w"]) ?? 0 } ?? [],
            count: count, textWidth: textWidth,
            known: rows.joined().compactMap { slot in slot.cell.map { (slot.columns, $0.widths) } }
        )
        var above: [Int: XMLElement] = [:], elements: [TablePart] = []
        for (row, slots) in zip(table.rows, rows) {
            elements.append(self.row(row, slots, grid: grid, above: &above))
        }
        var properties = original?.first("w:tblPr") ?? newProperties
        if grid.isChanged, original != nil, properties.first("w:tblW")?["w:type"] == "dxa" {
            properties = properties.setting(
                XMLElement("w:tblW", ["w:w": Self.twips(grid.all.reduce(0, +)), "w:type": "dxa"]),
                order: Self.tableOrder
            )
        }
        let gridElement = grid.isChanged || original == nil
            ? XMLElement("w:tblGrid", [:], grid.all.map { XMLElement("w:gridCol", ["w:w": Self.twips($0)]) })
            : original?.first("w:tblGrid")
        let front = isFirst ? marks(beside: "w:tr", in: original) : []
        let content = TablePart.joined(elements, &usedWrappers)
        let children = front + [properties, gridElement].compactMap(\.self) + content
        return XMLElement("w:tbl", original?.attributes ?? [], children.map(XMLNode.element))
    }

    private func marks(beside name: String, in original: XMLElement?) -> [XMLElement] {
        original.map { TablePart.marks(beside: name, in: $0).filter { !isRemoved($0) } } ?? []
    }

    /// The look of a new table: with lines around every cell.
    private var newProperties: XMLElement {
        let width = XMLElement("w:tblW", ["w:w": "0", "w:type": "auto"])
        let look = XMLElement("w:tblLook", [
            "w:val": "04A0", "w:firstRow": "1", "w:lastRow": "0", "w:firstColumn": "1", "w:lastColumn": "0",
            "w:noHBand": "0", "w:noVBand": "1",
        ])
        if let style = inline.shared.styles.named("table grid", kind: "table") {
            return XMLElement("w:tblPr", [:], [XMLElement("w:tblStyle", ["w:val": style.id]), width, look])
        }
        let borders = ["top", "left", "bottom", "right", "insideH", "insideV"].map {
            XMLElement("w:" + $0, ["w:val": "single", "w:sz": "4", "w:space": "0", "w:color": "auto"])
        }
        return XMLElement("w:tblPr", [:], [width, XMLElement("w:tblBorders", [:], borders), look])
    }

    private static func twips(_ points: Double) -> String { FileNumber.text(points * 20) }

    // MARK: Places

    private func slots(of table: WordTable) -> [[Slot]] {
        var open: [Int: Slot] = [:]
        return table.rows.map { row in
            var slots: [Slot] = [], column = 0, next: [Int: Slot] = [:]
            func goOn() {
                while let above = open[column] {
                    let slot = Slot(cell: nil, columns: above.columns, rowsBelow: above.rowsBelow - 1)
                    if slot.rowsBelow > 0 { next[column] = slot }
                    slots.append(slot)
                    column = above.columns.upperBound
                }
            }
            for cell in row.cells ?? row.source.flatMap({ sources.blocks[$0].cells }) ?? [] {
                goOn()
                let slot = Slot(cell: cell, columns: column..<column + cell.columns, rowsBelow: cell.rows - 1)
                if slot.rowsBelow > 0 { next[column] = slot }
                slots.append(slot)
                column = slot.columns.upperBound
            }
            goOn()
            open = next
            return slots
        }
    }

    // MARK: Rows

    private mutating func row(
        _ row: WordRow, _ slots: [Slot], grid: TableWidths, above: inout [Int: XMLElement]
    ) -> TablePart {
        let isFirst = takes(row.source), around = isFirst ? row.source.map { sources.blocks[$0].around } ?? [] : []
        var original = row.source.map { sources.blocks[$0].element }, cells: [TablePart] = []
        if row.cells == nil, let source = row.source {
            let element = unchanged(source)
            let parts = TablePart.parts("w:tc", in: element, owner: source)
            // The same cells in the same places. This is what nearly all rows are.
            if isFirst, !grid.isChanged, Self.places(of: parts) == Self.places(of: slots) {
                above = zip(slots.filter { $0.cell?.isGap != true }, parts).reduce(into: [:]) { looks, next in
                    looks[next.0.columns.lowerBound] = next.1.element.first("w:tcPr")
                }
                return TablePart(element: element, around: around)
            }
            original = element
            cells = parts.filter { $0.element.at("w:tcPr", "w:vMerge").map { $0["w:val"] == "restart" } ?? true }
        }
        let merged = original.map { Self.continuations(in: $0, owner: row.source ?? 0) } ?? [:]
        var elements: [TablePart] = [], looks: [Int: XMLElement] = [:], left: XMLElement?, before = 0, after = 0
        for (index, slot) in slots.enumerated() {
            if let cell = slot.cell, cell.isStillGap, index == 0 || index == slots.count - 1 {
                if index == 0 { before = cell.columns } else { after = cell.columns }
                if row.cells != nil { skip() }
                continue
            }
            var ready: TablePart?
            if slot.cell == nil {
                ready = merged[slot.columns]
            } else if !cells.isEmpty {
                // An unchanged row brings its cells along.
                ready = cells.removeFirst()
            }
            let top = above[slot.columns.lowerBound]
            let model = row.source == nil || slot.cell == nil ? top ?? left : left ?? top
            var part = cell(slot, ready: ready, model: model, grid: grid)
            // A copy of a row does not belong to the content controls.
            if !isFirst { part.around = [] }
            left = part.element.first("w:tcPr")
            looks[slot.columns.lowerBound] = left
            elements.append(part)
        }
        above = looks
        let properties = rowProperties(original, before: before, after: after, isNew: row.source == nil)
        let front = [original?.first("w:tblPrEx"), properties.children.isEmpty ? nil : properties].compactMap(\.self)
        let children = front + (isFirst ? marks(beside: "w:tc", in: original) : [])
            + TablePart.joined(elements, &usedWrappers)
        let attributes = (isFirst ? original : original.map(Self.copy))?.attributes ?? []
        return TablePart(element: XMLElement("w:tr", attributes, children.map(XMLNode.element)), around: around)
    }

    private func rowProperties(_ original: XMLElement?, before: Int, after: Int, isNew: Bool) -> XMLElement {
        var properties = original?.first("w:trPr") ?? XMLElement("w:trPr")
        for (name, width, count) in [("w:gridBefore", "w:wBefore", before), ("w:gridAfter", "w:wAfter", after)] {
            let old = properties.first(name)?.whole("w:val") ?? 0
            if count == old { continue }
            properties = properties.removing(width)
            properties = count == 0
                ? properties.removing(name)
                : properties.setting(XMLElement(name, ["w:val": String(count)]), order: Self.rowOrder)
        }
        return properties
    }

    /// The cells of a row in which one from above goes on.
    private static func continuations(in row: XMLElement, owner: Int) -> [Range<Int>: TablePart] {
        let cells = TablePart.parts("w:tc", in: row, owner: owner)
        var column = row.at("w:trPr", "w:gridBefore")?.whole("w:val") ?? 0
        return zip(cells, places(of: cells)).reduce(into: [:]) { all, next in
            let columns = column..<column + next.1.columns
            column = columns.upperBound
            if next.1.goesOn { all[columns] = next.0 }
        }
    }

    private struct Place: Equatable {
        let columns: Int
        let goesOn: Bool
        let isOpen: Bool
    }

    private static func places(of cells: [TablePart]) -> [Place] {
        cells.map { cell in
            let properties = cell.element.first("w:tcPr"), merge = properties?.first("w:vMerge")
            return Place(
                columns: max(1, properties?.first("w:gridSpan")?.whole("w:val") ?? 1),
                goesOn: merge != nil && merge?["w:val"] != "restart", isOpen: merge?["w:val"] == "restart"
            )
        }
    }

    private static func places(of slots: [Slot]) -> [Place] {
        slots.filter { $0.cell?.isGap != true }.map { slot in
            Place(
                columns: slot.columns.count, goesOn: slot.cell == nil, isOpen: slot.cell != nil && slot.rowsBelow > 0
            )
        }
    }

    // MARK: Cells

    /// - Parameters:
    ///   - ready: the cell of a row that nobody has changed.
    ///   - model: how a neighbour looks. A new cell looks the same.
    private mutating func cell(
        _ slot: Slot, ready: TablePart?, model: XMLElement?, grid: TableWidths
    ) -> TablePart {
        let source = slot.cell?.source, isFirst = takes(source)
        let around = ready?.around ?? (isFirst ? source.map { sources.blocks[$0].around } : nil) ?? []
        var original = ready?.element
        if original == nil, let source {
            original = slot.cell?.blocks == nil ? unchanged(source) : sources.blocks[source].element
        }
        var properties = original.map { $0.first("w:tcPr") ?? XMLElement("w:tcPr") }
            ?? Self.look(like: model)
        func set(_ name: String, _ attributes: KeyValuePairs<String, String?>?) {
            properties = attributes.map { properties.setting(XMLElement(name, $0), order: Self.cellOrder) }
                ?? properties.removing(name)
        }
        if grid.isChanged || original == nil {
            set("w:tcW", ["w:w": Self.twips(grid.all[slot.columns].reduce(0, +)), "w:type": "dxa"])
        }
        let span = slot.columns.count, oldSpan = properties.first("w:gridSpan")?.whole("w:val") ?? 1
        if span != oldSpan { set("w:gridSpan", span == 1 ? nil : ["w:val": String(span)]) }
        let merge: String? = slot.cell == nil ? "" : slot.rowsBelow > 0 ? "restart" : nil
        if merge != properties.first("w:vMerge").map({ $0["w:val"] == "restart" ? "restart" : "" }) {
            set("w:vMerge", merge.map { ["w:val": $0.isEmpty ? nil : $0] })
        }
        var content: [XMLElement]
        if let blocks = slot.cell?.blocks, ready == nil {
            content = ending(elements(for: blocks))
        } else {
            content = original?.elements.filter { $0.name != "w:tcPr" } ?? [XMLElement("w:p")]
        }
        if source != nil, !isFirst, ready == nil { content = content.map(Self.copy) }
        return TablePart(element: XMLElement(
            "w:tc", (isFirst || ready != nil ? original?.attributes : nil) ?? [],
            ([properties].filter { !$0.children.isEmpty } + content).map(XMLNode.element)
        ), around: around)
    }

    private static func look(like model: XMLElement?) -> XMLElement {
        ["w:cnfStyle", "w:gridSpan", "w:hMerge", "w:vMerge", "w:cellIns", "w:cellDel", "w:cellMerge", "w:tcPrChange"]
            .reduce(model ?? XMLElement("w:tcPr")) { $0.removing($1) }
    }
}

/// The width of each column in points.
struct TableWidths {
    let all: [Double]
    let isChanged: Bool

    /// - Parameter known: which cells the page has, and what it knows about their columns.
    init(_ original: [Double], count: Int, textWidth: Double, known: [(columns: Range<Int>, widths: [Double])]) {
        var widths = [Double?](repeating: nil, count: count)
        for cell in known where cell.widths.count == cell.columns.count {
            for (column, width) in zip(cell.columns, cell.widths) where width > 0 && widths[column] == nil {
                widths[column] = width
            }
        }
        let total = original.reduce(0, +), sum = widths.compactMap(\.self).reduce(0, +)
        if original.count == count, zip(original, widths).allSatisfy({ $1 == nil || $1 == $0 }) {
            all = original
            isChanged = false
            return
        }
        // Some programs leave out the widths. Then those of the cells count, and they stay.
        isChanged = total > 0 || sum > 0
        let unknown = widths.count { $0 == nil }
        let average = unknown == count ? (total > 0 ? total : textWidth) / Double(count) : sum / Double(count - unknown)
        let filled = widths.map { $0 ?? average }
        // A new column takes its room from the others.
        let scale = unknown > 0 && total > 0 ? total / filled.reduce(0, +) : 1
        all = filled.map { $0 * scale }
    }
}
