#if DEBUG
import Foundation
import FormulaCore
import SheetCore

/// An invented budget for the UI tests, with everything that the Excel screen can show.
enum DemoSheet {
    private static let rows = [
        ["Çykdajy", "Город", "Date", "Price", "Count", "Total"],
        ["Kagyz", "Aşgabat", "01.02.2027", "120", "3", "=D2*E2"],
        ["Билеты", "Сеул", "05.02.2027", "800", "2", "=D3*E3"],
        ["회의실", "서울", "05.02.2027", "350.5", "1", "=D4*E4"],
        ["Terjime", "Aşgabat", "11.02.2027", "95", "12", "=D5*E5"],
        ["Гостиница", "Сеул", "12.02.2027", "110", "8", "=D6*E6"],
    ]

    static func write(to url: URL) throws {
        var book = Workbook(sheetName: "Býujet")
        for (row, texts) in rows.enumerated() {
            for (column, text) in texts.enumerated() {
                try book.type(text, into: CellPosition(row: row, column: column), of: 1)
            }
        }
        try book.type("Jemi", into: cell("A8"), of: 1)
        try book.type("=SUM(F2:F6)", into: cell("F8"), of: 1)
        let titles = area("A1:F1"), sum = area("A8:F8")
        for change in [LookChange.bold(true), .textColor(.rgb(0xFFFFFF)), .fill(.rgb(0x1C7A3B))] {
            try book.change(look: change, in: [titles], of: 1)
        }
        try book.change(look: .bold(true), in: [sum], of: 1)
        try book.setLines(.top, in: [sum], of: 1)
        try book.change(look: .format("#,##0.00"), in: [area("D2:D6"), area("F2:F8")], of: 1)
        try book.setWidth(92, ofColumns: 0...5, of: 1)
        try book.freeze(rows: 1, columns: 1, of: 1)
        try book.startFilter(area("A1:F6"), in: 1)

        let other = book.addSheet(named: "Делегация")
        try book.type("Türkmençe mysal: ä, ç, ž, ň, ö, ş, ü, ý. Пример текста. 예시 문서입니다.", into: cell("A1"), of: other)
        try book.type("='Býujet'!F8/2", into: cell("B3"), of: other)
        // The formulas have no values before the app calculates them.
        let totals = SheetChart.Series(
            values: "'Býujet'!$F$2:$F$6", categories: "'Býujet'!$A$2:$A$6", name: "'Býujet'!$F$1"
        )
        let chart = SheetChart(kind: .columns, title: "Total", series: [totals])
        let corner = SheetObject.Place.Corner(cell: cell("B10"))
        try book.add(chart, to: 1, at: SheetObject.Place(start: corner, size: .to(.init(cell: cell("F24")))))
        try book.write(to: url)
    }

    private static func area(_ name: String) -> CellRange { CellRange(name) ?? CellRange(cell("A1")) }
    private static func cell(_ name: String) -> CellPosition { CellPosition(name) ?? CellPosition(row: 0, column: 0) }
}
#endif
