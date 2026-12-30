import Foundation
import FormulaCore
import Observation
import SheetCore
import StorageCore
import TextCore

/// A sheet as it is on the screen, with everything measured.
struct ShownSheet: Sendable {
    let state: WorkbookEngine.State
    let sheet: Sheet
    let columns, rows: SheetAxis
    let objects: [SheetObject]
    let filters: [SheetFilter]
    /// They stand in the file as text, so they are read only once.
    let merges: [CellRange]
    let columnRuns: [Sheet.ColumnRun]
    /// The numbers of the charts, by the number of the object.
    let charts: [Int: SheetChartData]

    var book: Workbook { state.book }

    init(_ state: WorkbookEngine.State, id: Int) {
        let sheet = state.book.sheet(id) ?? state.book.sheets[0]
        self.state = state
        self.sheet = sheet
        columns = sheet.columnAxis
        rows = sheet.rowAxis
        // A damaged drawing does not keep anybody from working with the cells.
        objects = (try? state.book.objects(of: sheet.id)) ?? []
        filters = sheet.filters
        merges = sheet.merges
        columnRuns = sheet.columnRuns
        var charts: [Int: SheetChartData] = [:]
        for object in objects {
            if case .chart(let chart) = object.content {
                charts[object.id] = state.book.data(of: chart, on: sheet.id)
            }
        }
        self.charts = charts
    }

    /// Measuring a large sheet takes a moment.
    nonisolated static func measured(_ state: WorkbookEngine.State, id: Int) async -> ShownSheet {
        ShownSheet(state, id: id)
    }
}

/// How much room texts need with the fonts of this device.
struct SheetMeasure: Sendable {
    let height: TextHeight
    /// In one line.
    let width: @Sendable (String, CellLook) -> Double
}

/// Turns all sheets that are not hidden into the pages of a PDF file.
typealias SheetPrinting = @Sendable (WorkbookEngine.State, String, URL, ProgressHandler) async throws -> Void

/// An Excel or CSV file on the screen.
@MainActor
@Observable
final class SheetModel {
    enum Phase: Equatable {
        case opening, ready
        case failed(String)
    }

    let file: DocumentFile
    @ObservationIgnored let measure: SheetMeasure
    private(set) var phase = Phase.opening
    /// Nil for an Excel file. A text file can only keep the values of one sheet.
    private(set) var form: CSVForm?
    private(set) var shown: ShownSheet?
    /// Each sheet remembers its own.
    var selections: [Int: SheetSelection] = [:]
    var zoom = 1.2
    /// What the user is typing at the moment.
    var edit: SheetEdit?
    var search = SheetSearch()
    /// What was copied last. Other apps get only its text.
    var clip: SheetClip?
    /// The chart or picture that the user has touched.
    var object: SheetObject.ID?
    private(set) var summary = SheetSummary()

    @ObservationIgnored private var engine: WorkbookEngine?
    /// The workbook reads from it, so it has to stay.
    @ObservationIgnored private var copy: TemporaryCopy?
    /// Changes come one after the other, in the order in which the user has made them.
    @ObservationIgnored private var last: Task<Void, Never>?

    init(file: DocumentFile, measure: SheetMeasure) {
        self.file = file
        self.measure = measure
        file.source = self
    }

    // MARK: Opening

    func open() async {
        guard engine == nil else { return }
        phase = .opening
        do {
            let copy = try await file.makeCopy(), url = try copy.file(), height = measure.height
            let isText = Self.textExtensions.contains(FileName.split(file.name).fileExtension.lowercased())
            let (engine, form) = try await file.jobs.run("Opening \"\(file.name)\"") { _ in
                defer { withExtendedLifetime(copy) {} }
                var book: Workbook, form: CSVForm?
                if isText { (book, form) = try Self.readText(url) } else { book = try Workbook(url) }
                book.fitUnknownRows(height)
                return (WorkbookEngine(book), form)
            }
            (self.engine, self.copy, self.form) = (engine, copy, form)
            let state = await engine.state
            shown = await ShownSheet.measured(state, id: state.book.firstShown)
            phase = .ready
            tellWhatIsMissing(state)
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    nonisolated static let textExtensions: Set = ["csv", "tsv", "tab"]

    nonisolated static func readText(_ url: URL) throws -> (Workbook, CSVForm) {
        guard let text = PlainText.decode(try Data(contentsOf: url)) else { throw SheetFileProblem.noText }
        var form = CSVForm(of: text)
        form.hasMark = true
        let name = FileName.split(url.lastPathComponent).stem
        return (try CSVReader.workbook(text, form, sheetName: name), form)
    }

    private func tellWhatIsMissing(_ state: WorkbookEngine.State) {
        if form != nil {
            file.say("""
                This is a text file. It keeps the values of one sheet, but no colors, formulas or charts. To keep \
                them, export it as an Excel file.
                """)
        }
        let missing = Set(state.book.sheets.flatMap(\.notShown)).sorted()
        if !missing.isEmpty {
            file.say("OmniDocs keeps these in the file, but does not show them: \(missing.joined(separator: ", ")).")
        }
    }

    // MARK: What is shown

    var book: Workbook? { shown?.book }
    var sheetID: Int { shown?.sheet.id ?? 0 }
    var state: WorkbookEngine.State? { shown?.state }
    /// Sheets that somebody has hidden are in a menu.
    var sheets: [Sheet] { book?.sheets.filter { $0.visibility == .visible } ?? [] }
    var hiddenSheets: [Sheet] { book?.sheets.filter { $0.visibility == .hidden } ?? [] }

    var selection: SheetSelection {
        get { selections[sheetID] ?? SheetSelection() }
        set { selections[sheetID] = newValue }
    }

    func show(sheet id: Int) async {
        guard let book, id != sheetID, book.sheet(id) != nil else { return }
        object = nil
        // In turn with the changes. Otherwise the end of a long one would bring the old sheet back.
        await inTurn { engine in
            let state = await engine.state
            if state.book.sheet(id) != nil { await self.show(state, id: id) }
        }
        if !search.query.isEmpty { await find() }
    }

    private func show(_ state: WorkbookEngine.State, id: Int) async {
        let measured = await ShownSheet.measured(state, id: id)
        // A newer one can have been faster.
        if let shown, shown.state.version > state.version { return }
        shown = measured
        if let object, !measured.objects.contains(where: { $0.id == object }) { self.object = nil }
    }

    /// Adds up the chosen cells.
    func summarize() async {
        guard let shown, !selection.isOneCell else {
            summary = SheetSummary()
            return
        }
        let range = selection.range, new = try? await Self.summary(shown, range)
        if let new, range == selection.range { summary = new }
    }

    private nonisolated static func summary(_ shown: ShownSheet, _ range: CellRange) async throws -> SheetSummary {
        try shown.book.summary(of: range, in: shown.sheet.id)
    }

    // MARK: Changing

    /// Everything that changes the workbook goes through here. When it does not work, the user gets to know why.
    /// - Parameter sheet: the one to show afterwards. Nil: the same.
    @discardableResult
    func change<Answer: Sendable>(
        _ title: String, sheet: (@Sendable (Answer) -> Int?)? = nil,
        _ edit: @escaping @Sendable (inout Workbook) throws -> Answer
    ) async -> Answer? {
        // What is typed at the moment belongs to a cell that the change could move.
        if self.edit != nil { guard await commit() else { return nil } }
        return await inTurn { engine in
            let (state, answer) = try await engine.change(title, edit)
            await self.show(state, id: sheet?(answer) ?? self.sheetID)
            self.noteChange()
            return answer
        }
    }

    /// Puts a text into a cell, unless it is there already.
    func enter(_ text: String, into cell: CellPosition, of id: Int) async {
        let height = measure.height
        await inTurn { engine in
            // Not the workbook on the screen: an earlier change can still be on its way.
            if await engine.state.book.typed(cell, of: id) == text { return }
            let (state, _) = try await engine.change("Typing") { book in
                try book.type(text, into: cell, of: id)
                book.fit(rows: cell.row...cell.row, of: id, height)
            }
            await self.show(state, id: self.sheetID)
            self.noteChange()
        }
    }

    private func noteChange() {
        // As in Excel: what was cut can be somewhere else now, or gone.
        if clip?.isCut == true { clip = nil }
        file.noteChange()
    }

    @discardableResult
    private func inTurn<Answer: Sendable>(
        _ work: @escaping @MainActor (WorkbookEngine) async throws -> Answer
    ) async -> Answer? {
        guard let engine else { return nil }
        let before = last
        let task = Task {
            await before?.value
            return await file.attempt { try await work(engine) }
        }
        last = Task { _ = await task.value }
        return await task.value
    }

    /// Waits until everything that was typed is in the workbook.
    func settle() async { await last?.value }

    func undo() async { await step { await $0.undo() } }
    func redo() async { await step { await $0.redo() } }

    private func step(_ go: @escaping @Sendable (WorkbookEngine) async -> WorkbookEngine.State) async {
        if let edit, let book {
            let text = FormulaTyping.closed(edit.text)
            guard (try? book.check(text, for: edit.cell, of: edit.sheet)) != nil else {
                // It cannot go into the cell, so only the typing is taken back.
                return await cancelEditing()
            }
            await commit()
        }
        await inTurn { engine in
            let state = await go(engine), id = self.sheetID
            await self.show(state, id: state.book.sheet(id) == nil ? state.book.firstShown : id)
            self.noteChange()
        }
    }

    /// Today and now can be different when the user comes back.
    func calculateAgain() async {
        await inTurn { engine in await self.show(await engine.calculateAgain(), id: self.sheetID) }
    }

    /// Why a formula keeps its old value.
    func problem(at cell: CellPosition) async -> FormulaProblem? {
        await engine?.problem(at: CellAddress(sheet: sheetID, cell: cell))
    }
}

// MARK: Saving

extension SheetModel: DocumentSource {
    func catchUp() async { await settle() }

    func writer() -> DocumentFile.Writer? {
        guard let engine, let copy else { return nil }
        let form = form, id = sheetID
        return { target in
            // Everything that is unchanged comes from there.
            defer { withExtendedLifetime(copy) {} }
            if let form {
                try await engine.state.book.csv(of: id, form).write(to: target)
            } else {
                try await engine.write(to: target)
            }
        }
    }

    /// False when the user wants to stay.
    func close() async -> Bool {
        guard await commit() else { return false }
        return await file.close()
    }

    /// The other format, as a new file next to this one.
    /// - Parameter print: only needed for a PDF file.
    func export(as kind: SheetExportKind, with print: SheetPrinting? = nil) async {
        guard await commit(), let engine, let copy else { return }
        await settle()
        let name = file.name, stem = FileName.split(name).stem, id = sheetID, form = form ?? CSVForm()
        let library = file.library, folder = file.folder
        await file.attempt {
            let paths = try await file.jobs.run("Exporting \"\(name)\"") { progress in
                defer { withExtendedLifetime(copy) {} }
                return try await library.create(in: folder) { folder in
                    let target = folder.appendingPathComponent("\(stem).\(kind.fileExtension)")
                    switch kind {
                    case .xlsx: try await engine.write(to: target)
                    case .pdf: try await print?(await engine.state, stem, target, progress)
                    case .csv(let separator):
                        var form = form
                        form.separator = separator
                        try await engine.state.book.csv(of: id, form).write(to: target)
                    }
                    return [target]
                }
            }
            if let path = paths.first { file.say("\"\(path.name)\" is ready, next to this file.") }
        }
    }
}

enum SheetExportKind: Hashable, Sendable {
    case xlsx, pdf
    case csv(CSVWriter.Separator)

    var fileExtension: String {
        switch self {
        case .xlsx: "xlsx"
        case .pdf: "pdf"
        case .csv(let separator): separator == .tab ? "tsv" : "csv"
        }
    }
}

enum SheetFileProblem: Error, LocalizedError {
    case noText

    var errorDescription: String? { "This file holds no text." }
}
