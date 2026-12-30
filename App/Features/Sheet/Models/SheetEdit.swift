import Foundation
import FormulaCore
import SheetCore

/// What the user is typing into a cell.
struct SheetEdit: Equatable, Sendable {
    /// A formula can point to cells of other sheets while it is typed.
    let sheet: Int
    let cell: CellPosition
    var text: String
    /// As text fields of iOS count.
    var cursor: Int
    /// The cells that the last touch has written into the formula.
    var pointed: Range<Int>?

    init(sheet: Int, cell: CellPosition, text: String) {
        self.sheet = sheet
        self.cell = cell
        self.text = text
        cursor = text.utf16.count
    }

    var isFormula: Bool { FormulaTyping.isFormula(text) }

    /// The text field has another text or another place for the cursor.
    mutating func typed(_ text: String, cursor: Int) {
        if text != self.text { pointed = nil }
        (self.text, self.cursor) = (text, cursor)
        if let pointed, pointed.upperBound != cursor { self.pointed = nil }
    }

    /// - Returns: whether the formula had a place for these cells.
    mutating func point(to range: CellRange, of sheet: Sheet) -> Bool {
        let reference = CellReference(range, sheet: sheet.id == self.sheet ? nil : sheet.name)
        guard let change = FormulaTyping.point(to: reference, in: text, at: cursor, replacing: pointed) else {
            return false
        }
        take(change)
        pointed = change.place
        return true
    }

    mutating func complete(_ function: String) {
        pointed = nil
        take(FormulaTyping.complete(function, in: text, at: cursor))
    }

    /// A sign from the row above the keyboard.
    mutating func insert(_ sign: String) {
        pointed = nil
        take(FormulaTyping.replaced(cursor..<cursor, in: text, by: sign))
    }

    private mutating func take(_ change: FormulaTyping.Change) {
        (text, cursor) = (change.text, change.place.upperBound)
    }
}

extension SheetModel {
    /// What the line above the sheet shows.
    var typed: String { edit?.text ?? book?.typed(selection.active, of: sheetID) ?? "" }

    var suggestions: [String] {
        edit.map { FormulaTyping.suggestions(for: $0.text, at: $0.cursor) } ?? []
    }

    /// - Parameter text: replaces what is in the cell. Nil: the user goes on with it.
    func beginEditing(with text: String? = nil) {
        guard edit == nil, let shown else { return }
        let cell = selection.active
        do {
            try shown.book.check("", for: cell, of: sheetID)
        } catch {
            file.problem = error.localizedDescription
            return
        }
        object = nil
        edit = SheetEdit(sheet: sheetID, cell: cell, text: text ?? shown.book.typed(cell, of: sheetID))
    }

    /// Puts what was typed into the cell. The next cell is ready at once, while the workbook is still calculated.
    /// - Parameter direction: where to go next.
    /// - Returns: false when the text has a mistake. Then the user can go on with it.
    @discardableResult
    func commit(_ direction: Workbook.Direction? = nil) async -> Bool {
        guard let work = startCommit(direction) else { return false }
        await work.value
        return true
    }

    /// The part of `commit` that must not wait, because the next letter is already on its way.
    /// - Returns: nil when the text has a mistake.
    @discardableResult
    func startCommit(_ direction: Workbook.Direction? = nil) -> Task<Void, Never>? {
        guard let edit, let book else {
            move(direction)
            return Task {}
        }
        let text = FormulaTyping.closed(edit.text), (id, cell) = (edit.sheet, edit.cell)
        do {
            try book.check(text, for: cell, of: id)
        } catch {
            file.problem = error.localizedDescription
            return nil
        }
        let isBack = id == sheetID, isSame = text == book.typed(cell, of: id), height = measure.height
        self.edit = nil
        if isBack { move(direction) }
        return Task {
            if !isBack { await show(sheet: id) }
            if isSame { return }
            await change("Typing") { book in
                try book.type(text, into: cell, of: id)
                book.fit(rows: cell.row...cell.row, of: id, height)
            }
        }
    }

    func cancelEditing() async {
        guard let edit else { return }
        self.edit = nil
        await show(sheet: edit.sheet)
    }

    /// Before the app goes to the background. A formula with a mistake stays open.
    func commitQuietly() async {
        guard let edit, let book, (try? book.check(edit.text, for: edit.cell, of: edit.sheet)) != nil else { return }
        await commit()
    }

    private func move(_ direction: Workbook.Direction?) {
        guard let direction, let shown else { return }
        selection = selection.advanced(direction, in: shown.sheet, shown.columns, shown.rows)
    }

    // MARK: Choosing

    /// A touch on cells. In a formula, it writes their name.
    /// - Returns: false when what is typed has a mistake.
    @discardableResult
    func choose(_ selection: SheetSelection) -> Bool {
        guard let shown else { return false }
        object = nil
        if edit != nil {
            if edit?.point(to: selection.range, of: shown.sheet) == true { return true }
            guard edit?.sheet == sheetID, startCommit() != nil else { return false }
        }
        self.selection = selection
        return true
    }

    func choose(_ cell: CellPosition) {
        if let shown { choose(SheetSelection(cell, in: shown.sheet)) }
    }

    /// An arrow key.
    func move(_ direction: Workbook.Direction, isExtending: Bool = false, isJumping: Bool = false) {
        guard let shown, edit == nil else { return }
        let sheet = shown.sheet, old = selection
        if isJumping {
            let target = shown.book.edge(from: old.active, direction, in: sheet.id)
            selection = isExtending ? old.extended(to: target, in: sheet) : SheetSelection(target, in: sheet)
        } else if isExtending {
            selection = old.resized(direction, in: sheet, shown.columns, shown.rows)
        } else {
            selection = old.moved(direction, in: sheet, shown.columns, shown.rows)
        }
    }

    /// - Parameter name: such as "B200", "A1:C5" or a name of the workbook, also with the name of a sheet.
    func go(to name: String) async {
        let text = name.trimmingCharacters(in: .whitespaces)
        let known = book?.names.first { $0.name.lowercased() == text.lowercased() }?.text
        guard let reference = CellReference(known ?? text) else {
            file.problem = "\"\(text)\" is not the name of a cell. Such a name looks like \"B200\"."
            return
        }
        if let sheet = reference.sheet {
            guard let found = book?.sheets.first(where: { $0.name.lowercased() == sheet.lowercased() }) else {
                file.problem = "There is no sheet with the name \"\(sheet)\"."
                return
            }
            await show(sheet: found.id)
        }
        if let shown { choose(SheetSelection(reference.range, in: shown.sheet)) }
    }
}
