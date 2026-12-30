import Foundation
import FormulaCore
import OOXMLCore

/// How a text file writes its table.
public struct CSVForm: Hashable, Sendable {
    public var separator: CSVWriter.Separator
    /// "1,5" means one and a half.
    public var hasDecimalComma: Bool
    public var lineEnd: String
    /// The sign at the beginning that tells Excel about UTF-8.
    public var hasMark: Bool

    public init(
        separator: CSVWriter.Separator = .comma, hasDecimalComma: Bool = false, lineEnd: String = "\r\n",
        hasMark: Bool = true
    ) {
        self.separator = separator
        self.hasDecimalComma = hasDecimalComma
        self.lineEnd = lineEnd
        self.hasMark = hasMark
    }

    /// Guesses from the first lines.
    public init(of text: String) {
        self.init()
        hasMark = text.unicodeScalars.first == "\u{FEFF}"
        lineEnd = text.utf8.contains(13) ? "\r\n" : "\n"
        let start = String(text.prefix(20_000))
        if let named = CSVReader.namedSeparator(start) {
            separator = named
        } else {
            let isCut = start.utf8.count < text.utf8.count
            let scores = CSVWriter.Separator.allCases.map { ($0, Self.score($0, start, isCut: isCut)) }
            separator = scores.max { $0.1 < $1.1 }.flatMap { $0.1 > 0 ? $0.0 : nil } ?? .comma
        }
        guard separator != .comma else { return }
        let fields = CSVReader.rows(start, separator, limit: 200).joined()
        let commas = fields.count { $0.wholeMatch(of: /-?[0-9]+(\.[0-9]{3})*,[0-9]+/) != nil }
        let points = fields.count { $0.wholeMatch(of: /-?[0-9]+(,[0-9]{3})*\.[0-9]+/) != nil }
        hasDecimalComma = commas > points
    }

    /// Many columns, and the same number in each line, speak for a sign.
    private static func score(_ separator: CSVWriter.Separator, _ text: String, isCut: Bool) -> Double {
        var lines = CSVReader.rows(text, separator, limit: 50).map(\.count)
        // Only a part of the last line may be there.
        if isCut, lines.count > 1 { lines.removeLast() }
        guard let most = lines.max(), most > 1 else { return 0 }
        let usual = Dictionary(grouping: lines) { $0 }.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }
        guard let usual, usual.key > 1 else { return 0.1 }
        // In "1,5;2,5" the commas belong to the numbers.
        let columns = Double(min(usual.key, 50)) * (separator == .comma ? 0.5 : 1)
        return Double(usual.value.count) / Double(lines.count) + columns / 1_000
    }
}

public enum CSVReader {
    /// Excel writes "sep=;" as the first line when somebody asks for it.
    static func namedSeparator(_ text: String) -> CSVWriter.Separator? {
        let line = text.drop { $0 == "\u{FEFF}" }.prefix { !$0.isNewline }
        guard line.lowercased().hasPrefix("sep="), let sign = line.dropFirst(4).first else { return nil }
        return CSVWriter.Separator(rawValue: String(sign))
    }

    /// The cells that another app has copied. They have tabs between them.
    public static func copied(_ text: String) -> [[String]] { rows(text, .tab) }

    /// The fields of each line. A field in quotation marks can have line ends inside.
    static func rows(_ text: String, _ separator: CSVWriter.Separator, limit: Int = .max) -> [[String]] {
        var rows: [[String]] = []
        read(text, separator) { row in
            rows.append(row)
            return rows.count < limit
        }
        return rows
    }

    /// - Parameter body: gets one line after the other, and returns whether it wants more.
    static func read(_ text: String, _ separator: CSVWriter.Separator, _ body: ([String]) throws -> Bool) rethrows {
        let sign = separator.rawValue.utf8.first ?? 44
        var text = text
        try text.withUTF8 { bytes in
            var place = bytes.starts(with: [0xEF, 0xBB, 0xBF]) ? 3 : 0
            var row: [String] = [], field: [UInt8] = []
            while place < bytes.count {
                field.removeAll(keepingCapacity: true)
                if bytes[place] == 34 {
                    place += 1
                    while place < bytes.count {
                        if bytes[place] == 34 {
                            guard place + 1 < bytes.count, bytes[place + 1] == 34 else {
                                place += 1
                                break
                            }
                            place += 1
                        }
                        field.append(bytes[place])
                        place += 1
                    }
                }
                let start = place
                while place < bytes.count, bytes[place] != sign, bytes[place] != 10, bytes[place] != 13 { place += 1 }
                field += bytes[start..<place]
                row.append(String(decoding: field, as: UTF8.self))
                if place < bytes.count, bytes[place] == sign {
                    place += 1
                    if place == bytes.count { row.append("") }
                    continue
                }
                if place + 1 < bytes.count, bytes[place] == 13, bytes[place + 1] == 10 { place += 1 }
                place += 1
                guard try body(row) else { return }
                row = []
            }
            if !row.isEmpty { _ = try body(row) }
        }
    }

    /// Numbers and dates become real ones, but only where the cell then shows the same as the file. So "007",
    /// "1-2" and long numbers of cards stay as they are.
    public static func workbook(
        _ text: String, _ form: CSVForm, sheetName: String, shortDate: String = "dd.mm.yyyy"
    ) throws -> Workbook {
        var book = Workbook(sheetName: SheetName.free(sheetName, among: []), shortDate: shortDate)
        var grid = CellGrid(), looks: [String: Int] = [:], number = 0, room = SheetReader.mostCells
        var isFirst = namedSeparator(text) != nil
        try read(text, form.separator) { row in
            if isFirst {
                isFirst = false
                return true
            }
            if number % 1_000 == 0 { try Task.checkCancellation() }
            room -= row.count
            guard number < CellPosition.rows, row.count <= CellPosition.columns, room >= 0 else {
                throw OfficeError.tooLarge
            }
            let cells = row.enumerated().compactMap { column, field -> Cell? in
                guard !field.isEmpty else { return nil }
                guard let (value, code) = value(of: field, form) else {
                    return Cell(column: column, value: .text(TableWriter.shortened(field)))
                }
                let look = looks[code] ?? book.styles.look(0, changedBy: .format(code))
                looks[code] = look
                return Cell(column: column, look: look, value: value)
            }
            if !cells.isEmpty { grid.changeRow(number) { $0.cells = cells } }
            number += 1
            return true
        }
        book.sheets[0].grid = grid
        return book
    }

    private static func value(of field: String, _ form: CSVForm) -> (CellValue, format: String)? {
        guard let first = field.utf8.first, first == 45 || (48...57).contains(first), field.utf8.count < 32 else {
            return nil
        }
        var text = field
        // "01.02.2027" is a date, also where numbers have a comma.
        if form.hasDecimalComma, field.utf8.count(where: { $0 == 46 }) != 2 || NumberText.read(field) == nil {
            text = swapped(field)
        }
        guard let reading = NumberText.read(text) else { return nil }
        let code: String
        if let format = reading.format, NumberFormat(format).isTime {
            code = field.contains("-") && !field.contains(":") ? "yyyy-mm-dd" : format
        } else {
            let decimals = text.firstIndex(of: ".").map { text.distance(from: $0, to: text.endIndex) - 1 } ?? 0
            let zeros = decimals > 0 ? "." + String(repeating: "0", count: decimals) : ""
            code = (text.contains(",") ? "#,##0" : "0") + zeros
        }
        let value = CellValue.number(reading.number)
        if NumberText.general(reading.number) == text { return (value, "General") }
        return NumberFormat(code).text(value) == text ? (value, code) : nil
    }

    /// Commas become points, and points commas.
    static func swapped(_ text: String) -> String {
        String(text.map { $0 == "," ? "." : $0 == "." ? "," : $0 })
    }
}

extension Workbook {
    /// A sheet as text, as its cells show it.
    /// - Parameter guards: a "'" in front of texts that Excel would calculate.
    public func csv(of id: Int, _ form: CSVForm, guards: Bool = false) throws -> Data {
        guard let sheet = sheet(id) else { return Data() }
        let writer = CSVWriter(separator: form.separator, guardsAgainstFormulas: guards)
        var data = form.hasMark ? Data([0xEF, 0xBB, 0xBF]) : Data(), next = 0
        let end = Data(form.lineEnd.utf8), sign = Data(form.separator.rawValue.utf8)
        try sheet.grid.forEachRow { number, row in
            guard let last = row.cells.last(where: { !$0.isBlank }) else { return }
            if number % 1_000 == 0 { try Task.checkCancellation() }
            // Lines without anything in them keep the others at their places.
            while next < number {
                data += end
                next += 1
            }
            var column = 0
            for cell in row.cells where cell.column <= last.column {
                while column < cell.column {
                    data += sign
                    column += 1
                }
                data += Data(field(cell, form, writer).utf8)
            }
            data += end
            next += 1
        }
        return data
    }

    private func field(_ cell: Cell, _ form: CSVForm, _ writer: CSVWriter) -> String {
        guard case .number(let number) = cell.value else { return writer.quoted(text: cell.value.text) }
        let format = styles[look: cell.look].format, text = shown(cell)
        // A date before 1900 has no text.
        if text.isEmpty { return NumberText.general(number) }
        let isPlain = text.utf8.allSatisfy { (48...57).contains($0) || [44, 45, 46].contains($0) }
        return writer.quoted(number: form.hasDecimalComma && isPlain && !format.isTime ? CSVReader.swapped(text) : text)
    }
}
