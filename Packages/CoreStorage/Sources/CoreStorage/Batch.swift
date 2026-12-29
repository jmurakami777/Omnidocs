extension Array {
    /// Goes on after a failure and reports the first one at the end.
    func each(_ work: (Element) async throws -> Void) async throws {
        var firstError: (any Error)?
        for element in self {
            try Task.checkCancellation()
            do {
                try await work(element)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }
}
