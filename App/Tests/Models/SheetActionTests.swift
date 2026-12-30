import Foundation
import FormulaCore
import SheetCore
import StorageCore
import Testing
@testable import OmniDocs

@MainActor
struct SheetActionTests {
    private let test: TestLibrary

    init() async throws { test = try await TestLibrary() }

    /// The invented budget that the screen tests use too.
    private func open() async throws -> SheetModel {
        let url = test.folder.url.appendingPathComponent("Documents/Budget.xlsx")
        try DemoSheet.write(to: url)
        if let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            try? FileManager.default.copyItem(at: url, to: URL(filePath: place).appending(path: "sheet-demo.xlsx"))
        }
        let file = DocumentFile(
            path: FilePath(.workspace, ["Budget.xlsx"]), folder: FilePath(), library: test.library,
            jobs: JobCenter(), questions: Prompt(pause: .zero)
        )
        let model = SheetModel(file: file, measure: TestLibrary.sheetMeasure)
        await model.open()
        try #require(model.phase == .ready)
        return model
    }

    private func text(_ name: String, _ model: SheetModel) -> String {
        guard let shown = model.shown, let found = shown.sheet.grid[cell(name)] else { return "" }
        return shown.book.shown(found)
    }

    private func choose(_ name: String, _ model: SheetModel) throws {
        model.choose(SheetSelection(area(name), in: try #require(model.shown).sheet))
    }

    @Test func demoHasWhatTheScreenTestsLookFor() async throws {
        let model = try await open()
        #expect(model.sheets.map(\.name) == ["Býujet", "Делегация"] && text("F8", model) == "4,330.50")
        #expect(model.hasFilter && model.isFrozen && model.shown?.objects.count == 1)
        #expect(model.chart(0)?.kind == .columns && text("C2", model) == "01.02.2027")
    }

    @Test func changesLooks() async throws {
        let model = try await open()
        try choose("D2:D3", model)
        await model.format(.bold(true))
        #expect(model.look.isBold)
        await model.changeDecimals(by: -1)
        #expect(text("D2", model) == "120.0")
        await model.format(.fontSize(30))
        #expect(model.shown?.rows.size(of: 1) == 41)
        await model.setLines(.outline)
        #expect(model.look.lines.keys.contains(.top) && !model.look.lines.keys.contains(.bottom))
        await model.clear(.look)
        #expect(!model.look.isBold && text("D2", model) == "120")
    }

    @Test func mergesAndSeparates() async throws {
        let model = try await open()
        try choose("A10:B11", model)
        await model.toggleMerge()
        #expect(model.isMerged && model.selection.range == area("A10:B11"))
        model.choose(cell("B11"))
        #expect(model.selection.active == cell("A10") && model.selection.range == area("A10:B11"))
        model.move(.right)
        #expect(model.selection.active == cell("C10"))
        try choose("A10", model)
        await model.toggleMerge()
        #expect(!model.isMerged && model.selection.isOneCell)
    }

    @Test func copiesCutsAndFills() async throws {
        let model = try await open()
        try choose("D2:D3", model)
        #expect(await model.copy() == "120.00\n800.00")
        try choose("H1", model)
        await model.paste(nil)
        #expect(text("H2", model) == "800.00" && model.selection.range == area("H1:H2"))
        await model.paste("Ä\t5\n=1+1\tб")
        #expect(text("H1", model) == "Ä" && text("H2", model) == "2.00" && text("I2", model) == "б")
        try choose("E2:E6", model)
        _ = await model.copy(isCut: true)
        try choose("J2", model)
        await model.paste(nil)
        #expect(model.clip == nil && text("E2", model).isEmpty && text("F2", model) == "360.00")
        try choose("A12", model)
        await model.paste("1\n2")
        await model.fill(to: area("A12:A15"))
        #expect(text("A15", model) == "4" && model.selection.range == area("A12:A15"))
        await model.fill(isDown: true)
        #expect(text("A15", model) == "1")
    }

    /// As in Excel. Otherwise the wrong cells would be emptied later.
    @Test func forgetsWhatWasCutAfterAChange() async throws {
        let model = try await open()
        try choose("D2:D3", model)
        _ = await model.copy()
        await model.insert(.rows)
        #expect(model.clip != nil)
        try choose("D4:D5", model)
        _ = await model.copy(isCut: true)
        #expect(model.clip?.isCut == true)
        await model.insert(.rows)
        #expect(model.clip == nil)
    }

    @Test func addsUp() async throws {
        let model = try await open()
        try choose("E2:E6", model)
        model.insertSum()
        #expect(model.edit?.text == "=SUM(E2:E6)" && model.edit?.cell == cell("E7"))
        await model.commit()
        #expect(text("E7", model) == "26")
        try choose("K20", model)
        model.insertSum()
        #expect(model.edit?.text == "=SUM(")
    }

    @Test func changesRowsAndColumns() async throws {
        let model = try await open()
        try choose("A2:A3", model)
        await model.insert(.rows)
        #expect(text("A4", model) == "Kagyz" && text("F10", model) == "4,330.50")
        await model.delete(.rows)
        #expect(text("A2", model) == "Kagyz" && model.selection.isOneCell)
        try choose("B:C", model)
        await model.resize(.columns, 1, to: 40)
        #expect(model.shown?.columns.size(of: 2) == model.shown?.columns.size(of: 1))
        await model.hide(.columns)
        #expect(model.shown?.columns.size(of: 1) == 0)
        try choose("A:D", model)
        await model.unhide(.columns)
        await model.fitColumns(0...3)
        // "Гостиница" has nine letters.
        #expect(model.shown?.columns.size(of: 0) ?? 0 > 50)
        #expect(model.shown?.columns.size(of: 1) ?? 0 > 0)
        await model.toggleFreeze()
        #expect(!model.isFrozen)
        try choose("A1", model)
        await model.toggleFreeze()
        #expect(!model.isFrozen && model.file.notice != nil)
    }

    @Test func sortsAndFilters() async throws {
        let model = try await open()
        try choose("D3", model)
        await model.sort(isDescending: false)
        #expect(["A2", "A3", "A4"].map { text($0, model) } == ["Terjime", "Гостиница", "Kagyz"])
        let filter = try #require(model.filter(at: cell("B1")))
        #expect(model.filter(at: cell("B2")) == nil)
        await model.setFilter(.texts(["Сеул"], blanks: false), column: 1, of: filter)
        #expect(model.shown?.sheet.isHidden(row: 1) == true && model.shown?.sheet.isHidden(row: 2) == false)
        await model.toggleFilter()
        #expect(!model.hasFilter && model.shown?.sheet.isHidden(row: 1) == false)
        await model.toggleFilter()
        #expect(model.hasFilter)
    }

    @Test func changesSheets() async throws {
        let model = try await open()
        await model.duplicateSheet(1)
        #expect(model.sheets.map(\.name) == ["Býujet", "Býujet (2)", "Делегация"] && model.sheetID == 3)
        await model.rename(3, to: " 예산 ")
        await model.moveSheet(3, by: 1)
        #expect(model.sheets.map(\.name) == ["Býujet", "Делегация", "예산"])
        await model.setVisible(false, sheet: 3)
        #expect(model.hiddenSheets.map(\.name) == ["예산"] && model.sheetID == 1)
        await model.setVisible(true, sheet: 3)
        #expect(model.sheetID == 3)
        await model.deleteSheet(3)
        #expect(model.sheets.count == 2 && model.sheetID == 2)
        await model.rename(2, to: "Býujet")
        #expect(model.file.problem != nil)
    }

    @Test func changesCharts() async throws {
        let model = try await open()
        try choose("D1:E6", model)
        await model.addChart(.line)
        let id = try #require(model.object)
        var chart = try #require(model.chart(id))
        #expect(id == 1 && chart.series.count == 2)
        chart.kind = .pie
        await model.changeChart(id, to: chart)
        await model.moveObject(id, to: SheetBox(x: 10, y: 10, width: 200, height: 100))
        #expect(model.chart(id)?.kind == .pie && model.shown?.objects.last?.place.start.cell == cell("A1"))
        await model.deleteObject(id)
        #expect(model.object == nil && model.shown?.objects.count == 1)
    }

    @Test func findsAndReplaces() async throws {
        let model = try await open()
        model.search.query = "сеул"
        await model.find()
        #expect(model.search.status == "1 of 2" && model.selection.active == cell("B3"))
        model.moveFound(by: -1)
        #expect(model.search.status == "2 of 2" && model.selection.active == cell("B6"))
        model.search.replacement = "Seul"
        #expect(await model.replaceFound(isAll: true) == 2 && model.search.hasFoundNothing)
        #expect(text("B3", model) == "Seul")
        model.endSearch()
        #expect(model.search.status.isEmpty)
    }

    @Test(arguments: [
        ("General", 1, "0.0"), ("General", -1, "0"), ("0", 1, "0.0"), ("#,##0.00", 1, "#,##0.000"),
        ("#,##0.00", -1, "#,##0.0"), ("#,##0.0", -1, "#,##0"), ("0.0%", -1, "0%"), ("0.00E+00", 1, "0.000E+00"),
        ("[$₩-412]#,##0", 1, "[$₩-412]#,##0.0"), ("#,##0.00\\ \"0.0\"", -1, "#,##0.0\\ \"0.0\""),
        ("0.0_);(0.0)", 1, "0.00_);(0.00)"),
    ] as [(String, Int, String)])
    func changesDecimals(_ code: String, _ step: Int, _ wanted: String) {
        #expect(SheetNumberFormat.changed(code, decimals: step) == wanted)
    }

    @Test func leavesFormatsWithoutDigitsAlone() {
        #expect(SheetNumberFormat.changed("dd.mm.yyyy", decimals: 1) == nil)
        #expect(SheetNumberFormat.changed("@", decimals: 1) == nil)
        for format in SheetNumberFormat.numbers + SheetNumberFormat.currencies {
            #expect(NumberFormat(format.code).text(.number(1_234.5)) != nil, "\(format.title)")
        }
    }
}
