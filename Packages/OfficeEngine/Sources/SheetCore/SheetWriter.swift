import FormulaCore
import Foundation
import OOXMLCore

/// Writes the part of a sheet.
struct SheetWriter {
    private var writer = XMLWriter()
    private var texts: SharedTexts

    /// - Parameter texts: gets every new text.
    static func data(of sheet: Sheet, texts: inout SharedTexts) throws -> Data {
        var writer = SheetWriter(texts: texts)
        texts = SharedTexts()
        defer { texts = writer.texts }
        try writer.write(sheet)
        return writer.writer.data
    }

    private init(texts: SharedTexts) { self.texts = texts }

    private mutating func write(_ sheet: Sheet) throws {
        writer.start(sheet.root.name, sheet.root.attributes)
        for child in sheet.root.children {
            switch child {
            case .element(let element) where element.name == "sheetData":
                writer.start("sheetData", element.attributes)
                try writeRows(sheet.grid)
                writer.end("sheetData")
            case .element(let element) where element.name == "dimension":
                writer.add(XMLElement("dimension", ["ref": Self.dimension(of: sheet.grid)]))
            case .element(let element): writer.add(element)
            case .text(let text): writer.text(text)
            case .other: break
            }
        }
        writer.end(sheet.root.name)
    }

    /// The area with cells.
    private static func dimension(of grid: CellGrid) -> String {
        var area: CellRange?
        grid.forEachRow { number, row in
            guard let first = row.cells.first, let last = row.cells.last else { return }
            let cells = CellRange(rows: number...number, columns: first.column...last.column)
            area = area?.union(cells) ?? cells
        }
        return area?.name ?? "A1"
    }

    private mutating func writeRows(_ grid: CellGrid) throws {
        try grid.forEachRow { number, row in
            try Task.checkCancellation()
            writer.start("row", [XMLAttribute("r", "\(number + 1)")] + row.attributes, isEmpty: row.cells.isEmpty)
            if row.cells.isEmpty { return }
            for cell in row.cells { write(cell, row: number) }
            writer.end("row")
        }
    }

    private mutating func write(_ cell: Cell, row: Int) {
        var attributes = [XMLAttribute("r", CellPosition(row: row, column: cell.column).name)]
        if cell.look > 0 { attributes.append(XMLAttribute("s", "\(cell.look)")) }
        let (type, text) = content(of: cell)
        if let type { attributes.append(XMLAttribute("t", type)) }
        attributes += cell.extras?.attributes ?? []
        let children = cell.extras?.children ?? []
        let isEmpty = cell.formula == nil && text == nil && children.isEmpty
        writer.start("c", attributes, isEmpty: isEmpty)
        if isEmpty { return }
        if let formula = cell.formula { write(formula) }
        if let text {
            writer.start("v")
            writer.text(text)
            writer.end("v")
        }
        for child in children { writer.add(child) }
        writer.end("c")
    }

    private mutating func content(of cell: Cell) -> (type: String?, text: String?) {
        switch cell.value {
        case .empty: return (nil, nil)
        case .number(let number): return (nil, CSVWriter.text(of: number))
        case .bool(let bool): return ("b", bool ? "1" : "0")
        case .error(let error): return ("e", error.rawValue)
        case .text(let text):
            if cell.formula != nil { return ("str", TableWriter.escaped(text)) }
            let number = cell.sharedText >= 0 ? cell.sharedText : texts.number(of: TableWriter.shortened(text))
            return ("s", "\(number)")
        }
    }

    private mutating func write(_ formula: CellFormula) {
        var attributes = formula.attributes
        if let area = formula.array {
            attributes = [XMLAttribute("t", "array"), XMLAttribute("ref", area.name)] + attributes
        }
        writer.start("f", attributes, isEmpty: formula.text.isEmpty)
        if formula.text.isEmpty { return }
        writer.text(formula.text)
        writer.end("f")
    }
}
