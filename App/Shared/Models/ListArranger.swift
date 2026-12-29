/// Sorts and filters without holding up the screen. A short list is ready at once, so that nothing flickers.
@MainActor
final class ListArranger<Element: Sendable> {
    private static var shortList: Int { 1_000 }
    private var task: Task<Void, Never>?

    /// - Parameter count: how many elements there are to sort.
    /// - Returns: whether the list is ready. Otherwise `show` is called later.
    func arrange(
        _ count: Int, _ work: @escaping @Sendable () -> [Element], show: @escaping @MainActor ([Element]) -> Void
    ) -> Bool {
        task?.cancel()
        task = nil
        if count <= Self.shortList {
            show(work())
            return true
        }
        task = Task {
            let elements = await Self.run(work)
            if !Task.isCancelled { show(elements) }
        }
        return false
    }

    private nonisolated static func run(_ work: @Sendable () -> [Element]) async -> [Element] { work() }
}
