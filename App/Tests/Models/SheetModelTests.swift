import Foundation
import FormulaCore
import SheetCore
import StorageCore
import Testing
@testable import OmniDocs

func cell(_ name: String) -> CellPosition { CellPosition(name) ?? CellPosition(row: 0, column: 0) }
func area(_ name: String) -> CellRange { CellRange(name) ?? CellRange(cell("A1")) }

@MainActor
struct SheetModelTests {
    private let test: TestLibrary

    init() async throws { test = try await TestLibrary() }

    private func url(_ name: String) -> URL { test.url(name) }

    private func open(_ texts: KeyValuePairs<String, String> = [:], name: String = "Býujet.xlsx") async throws
        -> SheetModel {
        if !FileManager.default.fileExists(atPath: url(name).path) {
            var book = Workbook()
            for (place, text) in texts { try book.type(text, into: cell(place), of: 1) }
            try book.write(to: url(name))
        }
        let file = DocumentFile(
            path: FilePath(.workspace, [name]), folder: FilePath(), library: test.library, jobs: JobCenter(),
            questions: Prompt(pause: .zero)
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

    private func type(_ text: String, into name: String, _ model: SheetModel) async {
        model.choose(cell(name))
        model.beginEditing(with: text)
        await model.commit()
    }

    // MARK: Typing

    @Test func typesAndCalculates() async throws {
        let model = try await open(["A1": "2", "A2": "=A1*10"])
        #expect(text("A2", model) == "20" && !model.file.hasUnsavedChanges)
        await type("5", into: "A1", model)
        #expect(text("A2", model) == "50" && model.file.hasUnsavedChanges && model.state?.undoTitle == "Typing")
        await model.undo()
        #expect(text("A2", model) == "20" && model.state?.redoTitle == "Typing")
        await model.redo()
        try await model.file.save()
        let saved = try Workbook(url("Býujet.xlsx"))
        #expect(saved.sheets[0].grid[cell("A2")]?.value == .number(50) && !model.file.hasUnsavedChanges)
    }

    @Test func nextCellIsReadyAtOnce() async throws {
        let model = try await open()
        model.beginEditing(with: "1")
        #expect(model.startCommit(.down) != nil && model.edit == nil && model.selection.active == cell("A2"))
        model.beginEditing(with: "2")
        #expect(model.startCommit(.right) != nil && model.selection.active == cell("B2"))
        await model.settle()
        #expect(await eventually { text("A2", model) == "2" } && text("A1", model) == "1")
    }

    /// The workbook on the screen can be one step behind.
    @Test func typesTheOldValueAgain() async throws {
        let model = try await open(["A1": "2"])
        model.beginEditing(with: "5")
        #expect(model.startCommit() != nil)
        model.beginEditing(with: "2")
        #expect(await model.commit())
        await model.settle()
        #expect(text("A1", model) == "2")
    }

    /// The cell would be somewhere else afterwards.
    @Test func writesBeforeRowsMove() async throws {
        let model = try await open(["A1": "2", "A2": "3"])
        model.beginEditing(with: "9")
        await model.insert(.rows)
        #expect(model.edit == nil && text("A1", model).isEmpty && text("A2", model) == "9" && text("A3", model) == "3")
        model.beginEditing(with: "=1+*2")
        await model.insert(.rows)
        #expect(text("A2", model) == "9" && model.edit?.text == "=1+*2" && model.file.problem != nil)
    }

    @Test func undoTakesBackWhatIsTyped() async throws {
        let model = try await open(["A1": "2"])
        await type("3", into: "A2", model)
        model.choose(cell("A1"))
        model.beginEditing(with: "9")
        await model.undo()
        #expect(text("A1", model) == "2" && text("A2", model) == "3" && model.state?.redoTitle == "Typing")
        await model.redo()
        #expect(text("A1", model) == "9")
        model.beginEditing(with: "=1+*2")
        await model.undo()
        #expect(model.edit == nil && text("A1", model) == "9")
    }

    @Test func anotherSheetStaysOnTheScreen() async throws {
        let model = try await open(["A1": "2"])
        await model.addSheet()
        let new = model.sheetID
        let change = Task { await model.insert(.rows) }
        await Task.yield()
        await model.show(sheet: 1)
        await change.value
        #expect(new != 1 && model.sheetID == 1)
    }

    @Test func goesOnWithAMistake() async throws {
        let model = try await open()
        model.beginEditing(with: "=1+*2")
        #expect(await !model.commit() && model.edit?.text == "=1+*2" && model.file.problem != nil)
        #expect(await !model.close())
        model.edit?.typed("=1+(2", cursor: 5)
        #expect(await model.commit() && text("A1", model) == "3" && model.typed == "=1+(2)")
        #expect(await model.close())
    }

    @Test func pointsToCells() async throws {
        let model = try await open(["A1": "2", "A2": "3"])
        await model.addSheet()
        #expect(model.sheets.map(\.name) == ["Sheet1", "Sheet2"] && model.sheetID == 2)
        model.beginEditing(with: "=")
        await model.show(sheet: 1)
        model.choose(cell("A1"))
        #expect(model.edit?.text == "=Sheet1!A1" && model.edit?.cell == cell("A1"))
        let shown = try #require(model.shown)
        model.choose(SheetSelection(area("A1:A2"), in: shown.sheet))
        #expect(model.edit?.text == "=Sheet1!A1:A2")
        model.edit?.typed("=SUM(", cursor: 5)
        model.choose(SheetSelection(area("A1:A2"), in: shown.sheet))
        #expect(await model.commit())
        #expect(model.sheetID == 2 && text("A1", model) == "5" && model.typed == "=SUM(Sheet1!A1:A2)")
    }

    @Test func aTouchFinishesWhatIsTyped() async throws {
        let model = try await open()
        model.beginEditing(with: "Salam")
        model.choose(cell("C3"))
        #expect(model.edit == nil && model.selection.active == cell("C3"))
        await model.settle()
        #expect(await eventually { text("A1", model) == "Salam" })
        model.beginEditing(with: "x")
        await model.cancelEditing()
        #expect(model.edit == nil && text("C3", model).isEmpty && model.typed.isEmpty)
    }

    @Test func suggestsFunctions() async throws {
        let model = try await open()
        model.beginEditing(with: "=su")
        #expect(model.suggestions.contains("SUM"))
        model.edit?.complete("SUM")
        model.edit?.insert("1")
        #expect(model.edit?.text == "=SUM(1" && model.edit?.cursor == 6)
    }

    // MARK: Moving

    @Test func movesWithTheKeys() async throws {
        let model = try await open(["A1": "1", "A2": "2", "A3": "3", "C1": "4"])
        model.move(.down, isJumping: true)
        #expect(model.selection.active == cell("A3"))
        model.move(.up, isExtending: true)
        #expect(model.selection.range == area("A2:A3") && model.selection.active == cell("A3"))
        await model.go(to: "Sheet1!C1")
        #expect(model.selection.title == "C1")
        await model.go(to: "Söz")
        #expect(model.file.problem?.contains("Söz") == true)
        await model.summarize()
        #expect(model.summary == SheetSummary())
        await model.go(to: "a1:a3")
        await model.summarize()
        #expect(model.summary.sum == 6)
    }

    // MARK: Files

    @Test func keepsTextFilesAsText() async throws {
        try test.file("Прайс.csv", "Ady;Baha\n007;1,5\nÝüpek;20\n")
        let model = try await open(name: "Прайс.csv")
        #expect(text("A2", model) == "007" && text("B2", model) == "1.5" && model.file.notice != nil)
        #expect(!model.canHaveSheets && model.form?.separator == .semicolon)
        await type("=B2*2", into: "C2", model)
        try await model.file.save()
        #expect(try test.text("Прайс.csv") == "\u{FEFF}Ady;Baha\n007;1,5;3\nÝüpek;20\n")
        await model.export(as: .xlsx)
        let book = try Workbook(url("Прайс.xlsx"))
        #expect(book.sheets[0].grid[cell("C2")]?.formula?.text == "B2*2")
    }

    @Test func exportsText() async throws {
        let model = try await open(["A1": "Ady", "B1": "007", "A2": "Ä, b", "B2": "2"])
        await model.export(as: .csv(.semicolon))
        #expect(try await test.names().contains("Býujet.csv"))
        #expect(try test.text("Býujet.csv").contains("\"Ä, b\";2"))
    }

    @Test func explainsWhatItCannotOpen() async throws {
        try test.file("a.xlsx", "Salam")
        let hub = try test.hub()
        let model = try #require(hub.document(for: FilePath(.workspace, ["a.xlsx"]))?.sheet)
        await model.open()
        guard case .failed(let reason) = model.phase else { return #expect(Bool(false), "\(model.phase)") }
        #expect(!reason.isEmpty && model.writer() == nil && model.typed.isEmpty)
        #expect(await model.close())
    }

    @Test func hubMakesAWorkbook() async throws {
        let hub = try test.hub()
        await hub.createWorkbook(named: "예산 Бюджет", in: FilePath())
        let model = try #require(hub.document?.sheet)
        await model.open()
        #expect(model.file.name == "예산 Бюджет.xlsx" && model.sheets.map(\.name) == ["Sheet1"])
        #expect(await hub.document?.close() == true)
    }
}
