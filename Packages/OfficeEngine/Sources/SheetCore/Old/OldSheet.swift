import Foundation
import FormulaCore
import OOXMLCore

/// One sheet of an old Excel file.
struct OldSheet {
    struct Book {
        let texts: [String]
        let looks: Int
        /// Nil since Excel 97.
        let encoding: String.Encoding?
    }

    private let book: Book
    private var cells: [Int: [Cell]] = [:]
    /// Where a formula stands whose text comes in the next record.
    private var waiting: (row: Int, column: Int, look: Int)?
    private var room: Int
    private var rows: [(number: Int, height: Int, flags: Int, look: Int)] = []
    private var columns: [XMLElement] = [], lastColumn = -1, merges: [CellRange] = []
    /// The first one counts the digits, the second one also the room around them.
    private var usualDigits: Int?, usualWidth: Double?, usualHeight: Double?
    private var frozen = (rows: 0, columns: 0), viewFlags = 0x02
    private var margins: [String: Double] = [:], page: [UInt8] = [], isFitted = false

    init(_ book: Book, room: Int) { (self.book, self.room) = (book, room) }

    var count: Int { cells.values.reduce(0) { $0 + $1.count } }

    mutating func read(_ records: inout OldRecords) throws {
        guard records.next()?.kind == .start else { throw OfficeError.damaged }
        var number = 0
        while let record = records.next() {
            number += 1
            if number % 1_000 == 0 { try Task.checkCancellation() }
            guard let kind = record.kind else { continue }
            if try readCell(kind, record.data) { continue }
            if kind == .result {
                guard let place = waiting else { continue }
                var reader = OldTextReader([record.data] + records.rest(), encoding: book.encoding)
                try add(.text(TableWriter.shortened(reader.text(isLong: true))), place.row, place.column, place.look)
                waiting = nil
            } else {
                readShape(kind, record.data)
            }
        }
    }

    // MARK: Cells

    /// - Returns: whether it was a cell.
    private mutating func readCell(_ kind: OldRecord.Kind, _ data: [UInt8]) throws -> Bool {
        let row = data.number16(0), column = data.number16(2), look = data.number16(4)
        switch kind {
        case .blank: try add(.empty, row, column, look)
        case .blanks:
            for (index, place) in stride(from: 4, to: data.count - 3, by: 2).enumerated() {
                try add(.empty, row, column + index, data.number16(place))
            }
        case .number: try add(.number(data.double(6)), row, column, look)
        case .shortNumber: try add(.number(Self.short(data.number32(6))), row, column, look)
        case .numbers:
            for (index, place) in stride(from: 4, to: data.count - 7, by: 6).enumerated() {
                let value = CellValue.number(Self.short(data.number32(place + 2)))
                try add(value, row, column + index, data.number16(place))
            }
        case .sharedText:
            let number = Int(data.number32(6))
            guard book.texts.indices.contains(number) else { throw OfficeError.damaged }
            try add(.text(book.texts[number]), row, column, look)
        case .text, .richText:
            var reader = OldTextReader([data], from: 6, encoding: book.encoding)
            try add(.text(TableWriter.shortened(reader.text(isLong: true))), row, column, look)
        case .boolOrError:
            guard data.count > 7 else { throw OfficeError.damaged }
            try add(Self.boolOrError(data[6], isError: data[7] != 0), row, column, look)
        case .formula: try addResult(data, row, column, look)
        default: return false
        }
        return true
    }

    /// Only what a formula gave the last time.
    private mutating func addResult(_ data: [UInt8], _ row: Int, _ column: Int, _ look: Int) throws {
        waiting = nil
        guard data.count >= 14 else { throw OfficeError.damaged }
        guard data.number16(12) == 0xFFFF else { return try add(.number(data.double(6)), row, column, look) }
        switch data[6] {
        case 0: waiting = (row, column, look)
        case 1, 2: try add(Self.boolOrError(data[8], isError: data[6] == 2), row, column, look)
        default: try add(.text(""), row, column, look)
        }
    }

    private mutating func add(_ value: CellValue, _ row: Int, _ column: Int, _ look: Int) throws {
        guard column < CellPosition.columns else { throw OfficeError.damaged }
        room -= 1
        guard room >= 0 else { throw OfficeError.tooLarge }
        var value = value
        if case .number(let number) = value, !number.isFinite { value = .error(.number) }
        cells[row, default: []].append(Cell(column: column, look: look < book.looks ? look : 0, value: value))
    }

    /// 30 bits of a number, whole or not, and maybe a hundred times as large.
    static func short(_ bits: UInt32) -> Double {
        let isWhole = bits & 2 != 0, isHundredfold = bits & 1 != 0
        let number = isWhole ? Double(Int32(bitPattern: bits) >> 2) : Double(bitPattern: UInt64(bits & ~3) << 32)
        return isHundredfold ? number / 100 : number
    }

    private static func boolOrError(_ code: UInt8, isError: Bool) -> CellValue {
        guard isError else { return .bool(code != 0) }
        let errors: [UInt8: CellError] = [
            0x00: .null, 0x07: .division, 0x0F: .value, 0x17: .reference, 0x1D: .name, 0x24: .number, 0x2A: .missing,
        ]
        return .error(errors[code] ?? .value)
    }

    // MARK: Everything else

    private mutating func readShape(_ kind: OldRecord.Kind, _ data: [UInt8]) {
        switch kind {
        case .row: rows.append((data.number16(0), data.number16(6), data.number16(12), data.number16(14) & 0xFFF))
        case .column: addColumn(data)
        case .merged:
            for place in stride(from: 2, to: data.count - 7, by: 8) {
                let (top, bottom) = (data.number16(place), data.number16(place + 2))
                let (left, right) = (data.number16(place + 4), data.number16(place + 6))
                guard top <= bottom, left <= right, right < CellPosition.columns else { continue }
                merges.append(CellRange(rows: top...bottom, columns: left...right))
            }
        case .usualWidth: usualDigits = data.number16(0)
        case .standardWidth: usualWidth = Double(data.number16(0)) / 256
        case .usualHeight: usualHeight = Double(data.number16(2)) / 20
        case .view: viewFlags = data.number16(0)
        case .pane: frozen = (data.number16(2), data.number16(0))
        case .leftMargin: margins["left"] = data.double(0)
        case .rightMargin: margins["right"] = data.double(0)
        case .topMargin: margins["top"] = data.double(0)
        case .bottomMargin: margins["bottom"] = data.double(0)
        case .page: page = data
        case .options: isFitted = data.number16(0) & 0x100 != 0
        default: break
        }
    }

    private mutating func addColumn(_ data: [UInt8]) {
        let first = data.number16(0), last = min(data.number16(2), 255), look = data.number16(6)
        // Two of the same column would be refused.
        guard first <= last, first > lastColumn else { return }
        lastColumn = last
        columns.append(XMLElement("col", [
            "min": "\(first + 1)", "max": "\(last + 1)", "width": "\(Double(data.number16(4)) / 256)",
            "style": look > 0 && look < book.looks ? "\(look)" : nil, "hidden": data.number16(8) & 1 != 0 ? "1" : nil,
            "customWidth": "1",
        ]))
    }

    // MARK: Making a new one

    func sheet(_ id: Int, _ name: String) -> Sheet {
        var grid = CellGrid()
        for (number, cells) in cells {
            // Cells can come twice, and then the last one counts.
            let sorted = cells.enumerated().sorted { ($0.element.column, $0.offset) < ($1.element.column, $1.offset) }
            var kept: [Cell] = []
            for (_, cell) in sorted {
                if kept.last?.column == cell.column { kept.removeLast() }
                kept.append(cell)
            }
            grid.changeRow(number) { $0.cells = kept }
        }
        for row in rows {
            let isHidden = row.flags & 0x20 != 0, isFixed = row.flags & 0x40 != 0, hasLook = row.flags & 0x80 != 0
            let height = row.height & 0x8000 == 0 ? Double(row.height) / 20 : 0
            guard isHidden || height > 0 && height != usualHeight || hasLook && row.look < book.looks else { continue }
            grid.changeRow(row.number) { new in
                if height > 0 { new[attribute: "ht"] = CSVWriter.text(of: min(height, Sheet.highestRow)) }
                if height > 0, isFixed { new[attribute: "customHeight"] = "1" }
                if isHidden { new[attribute: "hidden"] = "1" }
                if hasLook, row.look < book.looks {
                    new[attribute: "s"] = "\(row.look)"
                    new[attribute: "customFormat"] = "1"
                }
            }
        }
        var sheet = Sheet(id: id, name: name, grid: grid)
        setLayout(of: &sheet)
        return sheet
    }

    private func setLayout(of sheet: inout Sheet) {
        sheet.set(XMLElement("sheetFormatPr", [
            "baseColWidth": usualDigits.map { "\(min($0, 255))" }, "defaultColWidth": usualWidth.map { "\($0)" },
            "defaultRowHeight": "\(usualHeight ?? 12.75)",
        ]))
        if !columns.isEmpty { sheet.set(XMLElement("cols", [:], columns)) }
        if !merges.isEmpty { sheet.merges = merges }
        let flags = viewFlags
        sheet.changeView { view in
            var view = view
            view["showGridLines"] = flags & 0x02 == 0 ? "0" : nil
            view["rightToLeft"] = flags & 0x40 != 0 ? "1" : nil
            return view
        }
        // Without this sign, it is a window in two parts, with other numbers.
        if flags & 0x08 != 0, frozen.rows > 0 || frozen.columns > 0 { sheet.frozen = frozen }
        setPage(of: &sheet)
    }

    private func setPage(of sheet: inout Sheet) {
        func margin(_ name: String, _ usual: Double) -> String {
            let margin = margins[name] ?? usual
            return "\((0...50).contains(margin) ? margin : usual)"
        }
        sheet.set(XMLElement("pageMargins", [
            "left": margin("left", 0.75), "right": margin("right", 0.75), "top": margin("top", 1),
            "bottom": margin("bottom", 1), "header": "0.5", "footer": "0.5",
        ]))
        let flags = page.number16(10)
        // Without a printer, the other numbers say nothing.
        guard page.count >= 12, flags & 0x04 == 0 else { return }
        let scale = page.number16(2)
        sheet.set(XMLElement("pageSetup", [
            "paperSize": "\(page.number16(0))", "scale": (10...400).contains(scale) ? "\(scale)" : nil,
            "fitToWidth": isFitted ? "\(page.number16(6))" : nil, "fitToHeight": isFitted ? "\(page.number16(8))" : nil,
            "orientation": flags & 0x02 == 0 ? "landscape" : "portrait",
        ]))
        if isFitted { sheet.set(XMLElement("sheetPr", [:], [XMLElement("pageSetUpPr", ["fitToPage": "1"])])) }
    }
}
