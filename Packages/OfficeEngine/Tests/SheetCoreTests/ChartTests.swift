import Foundation
import FormulaCore
import OOXMLCore
import Testing
@testable import SheetCore

struct ChartTests {
    private func book() throws -> Workbook {
        try Workbook.with([
            "B1": "Söwda", "C1": "Расходы", "A2": "Ýanwar", "A3": "Fewral", "A4": "3월", "B2": "10", "B3": "12.5",
            "B4": "=B2*2", "C2": "4", "C3": "5", "C4": "6",
        ])
    }

    private let place = SheetObject.Place(
        start: .init(cell: cell("E2"), x: 6), size: .to(.init(cell: cell("K18"), y: 3))
    )

    private func chart(_ object: SheetObject?) -> SheetChart? {
        if case .chart(let chart) = object?.content { chart } else { nil }
    }

    @Test func findsTheNamesByItself() throws {
        let book = try book(), chart = try book.chart(.columns, from: range("B3"), of: 1)
        #expect(chart.series.map(\.values) == ["Sheet1!$B$2:$B$4", "Sheet1!$C$2:$C$4"])
        #expect(chart.series.map(\.name) == ["Sheet1!$B$1", "Sheet1!$C$1"])
        #expect(chart.series.first?.categories == "Sheet1!$A$2:$A$4")
        let data = book.data(of: chart, on: 1)
        #expect(data.categories == ["Ýanwar", "Fewral", "3월"] && data.series.map(\.name) == ["Söwda", "Расходы"])
        #expect(data.series[1].values == [4, 5, 6] && data.title == nil && !data.isCut)
        #expect(data.series.map(\.color) == [0x4472C4, 0xED7D31])
    }

    @Test func takesRowsWhenThereAreMoreColumns() throws {
        let book = try Workbook.with(["A1": "Aşgabat", "B1": "1", "C1": "2", "D1": "3"])
        let chart = try book.chart(.line, from: range("A1:D1"), of: 1), data = book.data(of: chart, on: 1)
        #expect(data.series.map(\.name) == ["Aşgabat"] && data.series.first?.values == [1, 2, 3])
        #expect(data.categories == ["1", "2", "3"] && data.title == "Aşgabat")
        #expect(throws: SheetProblem.nothingToDraw) { try book.chart(.line, from: range("F9"), of: 1) }
        let words = try Workbook.with(["A1": "a", "A2": "b"])
        #expect(throws: SheetProblem.nothingToDraw) { try words.chart(.pie, from: range("A1:A2"), of: 1) }
    }

    @Test(arguments: SheetChart.Kind.allCases)
    func writesEveryKind(_ kind: SheetChart.Kind) throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try book(), chart = try book.chart(kind, from: range("A1:C4"), of: 1)
        chart.title = "Hasabat <2027> & 보고서"
        chart.grouping = kind == .bars ? .stacked : .clustered
        #expect(try book.add(chart, to: 1, at: place) == 0)
        let again = try files.again(book, "chart-\(kind)(").book, objects = try again.objects(of: 1)
        #expect(objects.count == 1 && objects.first?.place == place)
        #expect(self.chart(objects.first) == chart)
        #expect(again.data(of: chart, on: 1).title == "Hasabat <2027> & 보고서")
    }

    @Test func changesMovesAndDeletes() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try book()
        var chart = try book.chart(.columns, from: range("A1:C4"), of: 1)
        try book.add(chart, to: 1, at: place)
        try book.add(try book.chart(.pie, from: range("A1:B4"), of: 1), to: 1, at: place)
        (book, _) = try files.again(book)
        chart.kind = .line
        chart.title = "Täze"
        chart.showsLegend = false
        try book.change(chart: 0, of: 1, to: chart)
        let target = SheetObject.Place(start: .init(cell: cell("B9")), size: .to(.init(cell: cell("D20"))))
        try book.move(object: 1, of: 1, to: target)
        (book, _) = try files.again(book)
        var objects = try book.objects(of: 1)
        #expect(self.chart(objects[0]) == chart && objects[1].place == target)
        try book.delete(object: 0, of: 1)
        let package: OfficePackage
        (book, package) = try files.again(book)
        objects = try book.objects(of: 1)
        #expect(objects.count == 1 && self.chart(objects.first)?.kind == .pie)
        #expect(package.names.count { $0.path.hasPrefix("/xl/charts/") } == 1)
    }

    /// A preview without a calculator shows the numbers in the file.
    @Test func keepsTheNumbersInTheFileFresh() async throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try book()
        try book.add(try book.chart(.columns, from: range("A1:C4"), of: 1), to: 1, at: place)
        let engine = WorkbookEngine(book)
        _ = try await engine.change("Type") { try $0.type("100", into: cell("B2"), of: 1) }
        let file = files.folder.appending(path: "fresh.xlsx")
        try await engine.write(to: file)
        let xml = try #require(try OfficePackage(file).xml(of: PartName("/xl/charts/chart1.xml")))
        let numbers = xml.descendants("c:numCache").first?.all("c:pt").compactMap { $0.first("c:v")?.text } ?? []
        #expect(numbers.compactMap(Double.init) == [100, 12.5, 200])
        #expect(xml.descendants("c:strCache").contains { $0.descendants("c:v").first?.text == "Ýanwar" })
    }

    @Test func followsCellsThatMove() throws {
        var book = try book()
        try book.add(try book.chart(.columns, from: range("A1:C4"), of: 1), to: 1, at: place)
        try book.insert(.rows, at: 0, count: 2, in: 1)
        try book.rename(1, to: "Täze ýyl")
        let object = try #require(try book.objects(of: 1).first), chart = try #require(chart(object))
        #expect(chart.series.first?.values == "'Täze ýyl'!$B$4:$B$6" && object.place.start.cell == cell("E4"))
        #expect(book.data(of: chart, on: 1).series.map(\.name) == ["Söwda", "Расходы"])
    }

    @Test func leavesOutHiddenRows() throws {
        var book = try book()
        let chart = try book.chart(.columns, from: range("A1:C4"), of: 1)
        try book.setHeight(0, ofRows: 2...2, of: 1)
        #expect(book.data(of: chart, on: 1).categories == ["Ýanwar", "3월"])
    }

    @Test func removesChartsWithTheirSheet() throws {
        let files = try TestBook()
        defer { files.remove() }
        var book = try book()
        let other = book.addSheet()
        try book.add(try book.chart(.columns, from: range("A1:C4"), of: 1), to: other, at: place)
        #expect(try book.objects(of: other).count == 1)
        try book.delete(sheet: other)
        let names = try files.again(book).package.names.map(\.path)
        #expect(!names.contains { $0.contains("chart") || $0.contains("draw") })
    }
}

struct SheetAxisTests {
    private let axis = SheetAxis(count: 1_000, standard: 10, sizes: [(2...3, 30), (5...5, 0), (999...999, 0)])

    @Test func knowsWhereEverythingIs() {
        #expect([0, 1, 2, 3, 4, 5, 6, 7].map(axis.start(of:)) == [0, 10, 20, 50, 80, 90, 90, 100])
        #expect(axis.length == 1_000 * 10 + 40 - 20 && axis.size(of: 3) == 30 && axis.size(of: 4) == 10)
        let places = [-5, 0, 19.9, 20, 49, 50, 79, 80, 89, 90, 100]
        #expect(places.map(axis.index(at:)) == [0, 0, 1, 2, 2, 3, 3, 4, 4, 6, 7])
        #expect(axis.index(at: 1e9) == 998)
        #expect(axis.indices(from: 15, to: 80) == 1...3 && axis.indices(from: 0, to: 5) == 0...0)
        #expect(axis.firstShown(from: 5, step: 1) == 6 && axis.firstShown(from: 5, step: -1) == 4)
        #expect(axis.firstShown(from: 999, step: 1) == nil)
    }

    @Test func reachesTheLastRowOfASheet() throws {
        var book = Workbook()
        try book.type("1", into: cell("A1048576"), of: 1)
        try book.setHeight(40, ofRows: 9...11, of: 1)
        try book.setHeight(0, ofRows: 20...29, of: 1)
        let sheet = try #require(book.sheet(1)), axis = sheet.rowAxis()
        #expect(axis.start(of: 12) == 255 && axis.start(of: 30) == 375)
        #expect(axis.index(at: axis.length - 1) == CellPosition.rows - 1)
        #expect(sheet.rowAxis(fitting: [0: 50]).start(of: 1) == 50)
    }

    @Test func placesFollowTheirCells() {
        let rows = SheetAxis(count: 100, standard: 15, sizes: [])
        let columns = SheetAxis(count: 100, standard: 50, sizes: [])
        let box = SheetBox(x: 60, y: 20, width: 200, height: 100)
        let place = SheetObject.Place(box, columns: columns, rows: rows)
        #expect(place.start == .init(cell: CellPosition(row: 1, column: 1), x: 10, y: 5))
        #expect(place.box(columns: columns, rows: rows) == box)
        let wide = SheetAxis(count: 100, standard: 50, sizes: [(0...0, 90)])
        #expect(place.box(columns: wide, rows: rows).x == 100)
    }
}
