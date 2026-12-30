import FormulaCore
import SheetCore

/// What the user looks for in a sheet.
struct SheetSearch: Equatable {
    var query = ""
    var replacement = ""
    var options = Workbook.SearchOptions()
    fileprivate(set) var found: [CellPosition] = []
    /// The place in the list that is chosen.
    fileprivate(set) var place: Int?

    var hasFoundNothing: Bool { !query.isEmpty && found.isEmpty }

    var status: String {
        if query.isEmpty { return "" }
        if found.isEmpty { return "Nothing found" }
        return place.map { "\($0 + 1) of \(found.count)" } ?? "\(found.count)"
    }
}

extension SheetModel {
    func find() async {
        let search = search
        guard let shown else { return }
        let found = await file.attempt { try await Self.find(search, in: shown) } ?? []
        // The user can have typed more in the meantime.
        guard search.query == self.search.query, search.options == self.search.options else { return }
        self.search.found = found
        let active = selection.active
        self.search.place = found.isEmpty ? nil : found.firstIndex { $0 >= active } ?? 0
        showFound()
    }

    private nonisolated static func find(_ search: SheetSearch, in shown: ShownSheet) async throws -> [CellPosition] {
        try shown.book.find(search.query, search.options, in: shown.sheet.id)
    }

    private func showFound() {
        if let place = search.place, search.found.indices.contains(place) { choose(search.found[place]) }
    }

    func moveFound(by step: Int) {
        let count = search.found.count
        guard count > 0 else { return }
        search.place = ((search.place ?? 0) + step + count) % count
        showFound()
    }

    func endSearch() { search = SheetSearch() }

    /// - Parameter isAll: otherwise only the cell that is chosen.
    /// - Returns: how many cells are different now.
    @discardableResult
    func replaceFound(isAll: Bool) async -> Int {
        let search = search, id = sheetID
        guard let place = search.place, search.found.indices.contains(place) else { return 0 }
        let cells = isAll ? search.found : [search.found[place]]
        let count = await change("Replace") { book in
            try book.replace(search.query, with: search.replacement, search.options, in: cells, of: id)
        }
        await find()
        return count ?? 0
    }
}
