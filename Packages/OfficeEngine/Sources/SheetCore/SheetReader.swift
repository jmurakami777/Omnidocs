import FormulaCore
import OOXMLCore
import Foundation

/// Reads the part of a sheet row by row, because it can be very large.
struct SheetReader {
    /// More filled cells than a phone can work with.
    static let mostCells = 2_000_000

    private var scanner: XMLScanner
    private var texts: SharedTexts
    private var room: Int
    private var grid = CellGrid()
    /// Formulas that many cells share. Only the first one of them has the text.
    private var shared: [String: (text: String, cell: CellPosition)] = [:]
    /// How many letters the copies of shared formulas may still have, all together.
    private var roomForFormulas = 100_000_000
    private var looks: [[XMLAttribute]: [XMLAttribute]] = [:]

    /// - Parameters:
    ///   - texts: gets the texts with several looks that stand in the cells themselves.
    ///   - room: how many cells may still come.
    /// - Returns: everything but the rows, and the rows.
    static func read(
        _ data: Data, texts: inout SharedTexts, room: inout Int
    ) throws(OfficeError) -> (root: XMLElement, grid: CellGrid) {
        var reader = SheetReader(scanner: XMLScanner(data), texts: texts, room: room)
        texts = SharedTexts()
        do {
            let root = try reader.root()
            (texts, room) = (reader.texts, reader.room)
            return (root, reader.grid)
        } catch let error as OfficeError {
            throw error
        } catch let error as XMLError {
            throw OfficeError(error)
        } catch {
            throw .damaged
        }
    }

    private init(scanner: XMLScanner, texts: SharedTexts, room: Int) {
        self.scanner = scanner
        self.texts = texts
        self.room = room
    }

    private mutating func root() throws -> XMLElement {
        guard case .start(let name, let attributes, let isEmpty)? = try scanner.next() else {
            throw OfficeError.damaged
        }
        var root = XMLElement(name, attributes, [])
        if isEmpty { return root }
        while let token = try scanner.next() {
            switch token {
            case .start("sheetData", let attributes, let isEmpty):
                if !isEmpty { try readRows() }
                root.children.append(.element(XMLElement("sheetData", attributes)))
            case .start(let name, let attributes, let isEmpty):
                let element = isEmpty ? XMLElement(name, attributes)
                    : try XMLElement(rest: &scanner, name: name, attributes)
                root.children.append(.element(element))
            case .end: return root
            case .text(let text): root.children.append(.text(text))
            case .other(let text): root.children.append(.other(text))
            }
        }
        throw OfficeError.damaged
    }

    // MARK: Rows

    private mutating func readRows() throws {
        var next = 0
        while let token = try scanner.next() {
            switch token {
            case .start("row", let attributes, let isEmpty):
                let number = attributes.first { $0.name == "r" }
                    .flatMap { FileNumber.whole($0.value) }.map { $0 - 1 } ?? next
                guard (0..<CellPosition.rows).contains(number) else { throw OfficeError.damaged }
                next = number + 1
                var row = Row()
                row.attributes = interned(attributes.filter { $0.name != "r" && $0.name != "spans" })
                if !isEmpty { row.cells = try readCells(row: number) }
                try Task.checkCancellation()
                grid.changeRow(number) { $0 = row }
            case .start(let name, let attributes, isEmpty: false):
                _ = try XMLElement(rest: &scanner, name: name, attributes)
            case .end: return
            default: break
            }
        }
    }

    /// Most rows have the same attributes.
    private mutating func interned(_ attributes: [XMLAttribute]) -> [XMLAttribute] {
        if attributes.isEmpty { return [] }
        if let known = looks[attributes] { return known }
        looks[attributes] = attributes
        return attributes
    }

    private mutating func readCells(row: Int) throws -> [Cell] {
        var cells: [Cell] = [], isInOrder = true
        while let token = try scanner.next() {
            switch token {
            case .start("c", let attributes, let isEmpty):
                let last = cells.last?.column ?? -1, cell = try readCell(row, last + 1, attributes, isEmpty)
                room -= 1
                guard room >= 0 else { throw OfficeError.tooLarge }
                if cell.column <= last { isInOrder = false }
                cells.append(cell)
            case .start(let name, let attributes, isEmpty: false):
                _ = try XMLElement(rest: &scanner, name: name, attributes)
            case .end: return isInOrder ? cells : Self.sorted(cells)
            default: break
            }
        }
        return cells
    }

    /// Of two cells in the same place the last one counts.
    private static func sorted(_ cells: [Cell]) -> [Cell] {
        Dictionary(cells.map { ($0.column, $0) }) { $1 }.values.sorted { $0.column < $1.column }
    }

    // MARK: Cells

    private mutating func readCell(
        _ row: Int, _ next: Int, _ attributes: [XMLAttribute], _ isEmpty: Bool
    ) throws -> Cell {
        var cell = Cell(column: next), type = "n", others: [XMLAttribute] = [], children: [XMLElement] = []
        for attribute in attributes {
            switch attribute.name {
            case "r":
                guard let place = CellPosition(attribute.value) else { throw OfficeError.damaged }
                cell.column = place.column
            case "s": cell.look = max(0, FileNumber.whole(attribute.value) ?? 0)
            case "t": type = attribute.value
            default: others.append(attribute)
            }
        }
        guard (0..<CellPosition.columns).contains(cell.column) else { throw OfficeError.damaged }
        var text: String?
        while !isEmpty, let token = try scanner.next() {
            guard case .start(let name, let attributes, let isEmpty) = token else {
                if case .end = token { break }
                continue
            }
            if name == "v" || name == "f" {
                let content = isEmpty ? "" : try readText()
                if name == "v" { text = content } else {
                    cell.formula = try formula(content, attributes, CellPosition(row: row, column: cell.column))
                }
                continue
            }
            let element = isEmpty ? XMLElement(name, attributes)
                : try XMLElement(rest: &scanner, name: name, attributes)
            if name == "is" { read(element, into: &cell) } else { children.append(element) }
        }
        if let text { read(text, type, into: &cell) }
        if !others.isEmpty || !children.isEmpty { cell.extras = CellExtras(attributes: others, children: children) }
        return cell
    }

    /// Up to the end of the element.
    private mutating func readText() throws -> String {
        var text = ""
        while let token = try scanner.next() {
            switch token {
            case .text(let part): text += part
            case .end: return text
            case .start(let name, let attributes, isEmpty: false):
                _ = try XMLElement(rest: &scanner, name: name, attributes)
            default: break
            }
        }
        return text
    }

    private func read(_ text: String, _ type: String, into cell: inout Cell) {
        switch type {
        case "s":
            guard let number = Int32(text), texts.texts.indices.contains(Int(number)) else { return }
            cell.value = .text(texts.texts[Int(number)])
            cell.sharedText = number
        case "str", "inlineStr": cell.value = .text(SharedTexts.unescaped(text))
        case "b": cell.value = .bool(text == "1" || text == "true")
        case "e": cell.value = .error(CellError(rawValue: text) ?? .value)
        case "d":
            let plain = text.replacing("T", with: " ").replacing("Z", with: "")
            cell.value = NumberText.read(plain).map { .number($0.number) } ?? .text(text)
        default: if let number = Double(text), number.isFinite { cell.value = .number(number) }
        }
    }

    /// A text that stands in the cell itself. From now on it is in the list, like all others.
    private mutating func read(_ element: XMLElement, into cell: inout Cell) {
        let isPlain = element.elements.allSatisfy { $0.name == "t" }
        cell.value = .text(SharedTexts.text(of: element))
        if !isPlain { cell.sharedText = texts.add(XMLElement("si", element.attributes, element.children)) }
    }

    private mutating func formula(
        _ text: String, _ attributes: [XMLAttribute], _ cell: CellPosition
    ) throws(OfficeError) -> CellFormula {
        func value(_ name: String) -> String? { attributes.first { $0.name == name }?.value }
        let type = value("t"), hidden = ["t", "ref", "si"]
        let others = attributes.filter { !hidden.contains($0.name) }
        switch type {
        case "shared":
            guard let number = value("si") else { return CellFormula(text, attributes: others) }
            if !text.isEmpty {
                shared[number] = (text, cell)
                return CellFormula(text, attributes: others)
            }
            guard let first = shared[number] else { return CellFormula("", attributes: others) }
            roomForFormulas -= first.text.utf8.count
            guard roomForFormulas >= 0 else { throw .tooLarge }
            let rows = cell.row - first.cell.row, columns = cell.column - first.cell.column
            let text = FormulaText.changed(first.text, in: "", by: .copied(rows: rows, columns: columns))
            return CellFormula(text, attributes: others)
        case "array": return CellFormula(text, array: value("ref").flatMap { CellRange($0) }, attributes: others)
        case "dataTable": return CellFormula(text, attributes: attributes)
        default: return CellFormula(text, attributes: others)
        }
    }
}
