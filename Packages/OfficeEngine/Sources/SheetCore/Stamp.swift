import Synchronization

/// Numbers that never come twice while the app runs.
enum Stamp {
    private static let last = Atomic<Int>(0)

    static func next() -> Int { last.wrappingAdd(1, ordering: .relaxed).newValue }
}
