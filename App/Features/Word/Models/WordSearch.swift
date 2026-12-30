/// What the user looks for in the text, and what is to take its place.
struct WordSearch: Equatable {
    var query = ""
    var replacement = ""
    var options = WordFindOptions()
    var found = WordFound()

    var hasFoundNothing: Bool { !query.isEmpty && found.count == 0 }
}

extension WordModel {
    /// Shows the first place after the cursor. Without a query, all marks go.
    func find() async {
        let search = search
        if let found = await ask({ try await $0.find(search.query, search.options) }) { self.search.found = found }
    }

    func endSearch() async {
        search.query = ""
        await find()
    }

    /// - Parameter direction: 1 for the next place, -1 for the one before, 0 for the same one.
    func moveFound(by direction: Int) async {
        if let found = await ask({ try await $0.moveFound(direction) }) { search.found = found }
    }

    /// The place that the page shows. Goes on to the next one.
    func replaceFound() async {
        await run(.replace(with: search.replacement))
        await moveFound(by: 0)
    }

    /// - Returns: how many places there were.
    func replaceAllFound() async -> Int {
        let count = search.found.count
        guard await run(.replaceAll(with: search.replacement)) else { return 0 }
        await moveFound(by: 0)
        return count
    }
}
