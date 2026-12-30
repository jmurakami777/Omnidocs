/// What happens to the cells that formulas name.
public enum ReferenceChange: Equatable, Sendable {
    public enum Axis: Sendable { case rows, columns }

    /// The formula itself goes to another place. Only what is not fixed goes along.
    case copied(rows: Int, columns: Int)
    case inserted(Axis, at: Int, count: Int, sheet: String)
    case deleted(Axis, at: Int, count: Int, sheet: String)
    /// Cells are cut out and put in at another place.
    case moved(CellRange, sheet: String, to: CellPosition, inSheet: String)
    case renamed(sheet: String, to: String)
    case removed(sheet: String)
}

/// Changes only the references, and keeps every other sign of a formula.
public enum FormulaText {
    /// - Parameters:
    ///   - text: without the "=" in front.
    ///   - sheet: where the formula stands.
    public static func changed(_ text: String, in sheet: String, by change: ReferenceChange) -> String {
        var new = "", isChanged = false
        for token in FormulaScanner.tokens(of: text) {
            guard let replaced = replacement(for: token, sheet, change), replaced != token.text else {
                new += token.text
                continue
            }
            new += replaced
            isChanged = true
        }
        return isChanged ? new : text
    }

    /// For lists of cells, such as those of a format or of a link. Nil: nothing is left.
    public static func changed(_ range: CellRange, in sheet: String, by change: ReferenceChange) -> CellRange? {
        change.applied(to: CellReference(range), in: sheet)?.range
    }

    private static func replacement(
        for token: FormulaToken, _ sheet: String, _ change: ReferenceChange
    ) -> String? {
        switch token.kind {
        case .reference(let reference):
            if case .removed(let removed) = change {
                return reference.sheet?.isSheet(removed) == true ? CellError.reference.rawValue : nil
            }
            guard let new = change.applied(to: reference, in: sheet) else {
                let owner = reference.sheet.map { CellReference.quoted($0) + "!" } ?? ""
                return owner + CellError.reference.rawValue
            }
            return new == reference ? nil : new.text
        case .name(let name, let owner?):
            return renamed(owner, change).map { $0 == nil ? CellError.name.rawValue : ($0 ?? "") + "!" + name }
        case .lostReference where token.text.contains("!#"):
            guard let end = token.text.lastIndex(of: "!").map({ token.text[..<$0] }),
                let mark = end.lastIndex(of: "!") else { return nil }
            let owner = CellReference(String(token.text[..<mark]) + "!A1")?.sheet
            return owner.flatMap { renamed($0, change) }.map { ($0 ?? "") + ($0 == nil ? "" : "!") + "#REF!" }
        default:
            return nil
        }
    }

    /// - Returns: nil when nothing changes, and nil inside when the sheet is gone.
    private static func renamed(_ sheet: String, _ change: ReferenceChange) -> String?? {
        switch change {
        case .renamed(let old, let new) where sheet.isSheet(old): .some(CellReference.quoted(new))
        case .removed(let old) where sheet.isSheet(old): .some(nil)
        default: nil
        }
    }
}

extension String {
    /// The names of two sheets never differ only in small and capital letters.
    package func isSheet(_ other: String) -> Bool { self == other || folded == other.folded }
}

extension ReferenceChange {
    /// - Returns: nil when none of the cells is left.
    func applied(to reference: CellReference, in home: String) -> CellReference? {
        let sheet = reference.sheet ?? home
        switch self {
        case .copied(let rows, let columns):
            return Self.copied(reference, rows, columns)
        case .inserted(let axis, let place, let count, let changed) where sheet.isSheet(changed):
            return reference.mapped(axis) { first, last in
                let limit = axis == .rows ? CellPosition.rows : CellPosition.columns
                let start = first >= place ? first + count : first, end = last >= place ? last + count : last
                return start < limit ? (start, min(end, limit - 1)) : nil
            }
        case .deleted(let axis, let place, let count, let changed) where sheet.isSheet(changed):
            return reference.mapped(axis) { first, last in
                let start = first < place ? first : max(place, first - count)
                let end = last < place ? last : max(place - 1, last - count)
                return start <= end ? (start, end) : nil
            }
        case .moved(let cells, let from, let target, let to) where sheet.isSheet(from):
            guard cells.contains(reference.range) else { return reference }
            var moved = Self.shifted(reference, target.row - cells.start.row, target.column - cells.start.column)
            if !from.isSheet(to) { moved?.sheet = to.isSheet(home) ? nil : to }
            return moved
        case .renamed(let old, let new):
            guard reference.sheet?.isSheet(old) == true else { return reference }
            var renamed = reference
            renamed.sheet = new
            return renamed
        case .removed(let old):
            return reference.sheet?.isSheet(old) == true ? nil : reference
        case .inserted, .deleted, .moved:
            return reference
        }
    }

    private static func copied(_ reference: CellReference, _ rows: Int, _ columns: Int) -> CellReference? {
        func copied(_ corner: CellReference.Corner) -> CellReference.Corner? {
            var corner = corner
            if !corner.isRowFixed { corner.row = corner.row.map { $0 + rows } }
            if !corner.isColumnFixed { corner.column = corner.column.map { $0 + columns } }
            return corner.isInside ? corner : nil
        }
        guard let start = copied(reference.start) else { return nil }
        guard let end = reference.end else { return CellReference(sheet: reference.sheet, start: start) }
        return copied(end).map { CellReference(sheet: reference.sheet, start: start, end: $0) }
    }

    private static func shifted(_ reference: CellReference, _ rows: Int, _ columns: Int) -> CellReference? {
        func shifted(_ corner: CellReference.Corner) -> CellReference.Corner {
            var corner = corner
            corner.row = corner.row.map { $0 + rows }
            corner.column = corner.column.map { $0 + columns }
            return corner
        }
        let new = CellReference(
            sheet: reference.sheet, start: shifted(reference.start), end: reference.end.map(shifted)
        )
        return new.start.isInside && new.end?.isInside != false ? new : nil
    }
}

extension CellReference.Corner {
    fileprivate var isInside: Bool {
        (0..<CellPosition.rows).contains(row ?? 0) && (0..<CellPosition.columns).contains(column ?? 0)
    }
}

extension CellReference {
    /// - Parameter change: gets the first and the last row or column. Nil: they are gone.
    fileprivate func mapped(
        _ axis: ReferenceChange.Axis, _ change: (Int, Int) -> (Int, Int)?
    ) -> CellReference? {
        let place: WritableKeyPath<Corner, Int?> = axis == .rows ? \.row : \.column
        guard let first = start[keyPath: place] else { return self }
        let last = end?[keyPath: place] ?? first
        guard let (low, high) = change(min(first, last), max(first, last)) else { return nil }
        var new = self
        new.start[keyPath: place] = first <= last ? low : high
        new.end?[keyPath: place] = first <= last ? high : low
        return new
    }
}

extension FormulaText {
    /// Cells of the own sheet get its name in front, because the formula goes to another one.
    package static func naming(_ sheet: String, in text: String) -> String {
        FormulaScanner.tokens(of: text).map { token in
            guard case .reference(var reference) = token.kind, reference.sheet == nil else { return String(token.text) }
            reference.sheet = sheet
            return reference.text
        }.joined()
    }
}
