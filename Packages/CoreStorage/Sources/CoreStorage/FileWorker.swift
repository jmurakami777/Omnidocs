import Dispatch
import GRDB
import StorageCore

/// Runs file work, which can block for a long time, on a thread of its own. The few threads that
/// all Swift tasks share stay free. One worker does one thing after the other.
actor FileWorker {
    #if canImport(Darwin)
    private let queue = DispatchSerialQueue(label: "com.omnidocs.files", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    /// Throws `StorageError` or `CancellationError`, nothing else.
    func run<Value: Sendable>(_ work: @Sendable () throws -> Value) throws -> Value {
        do {
            return try work()
        } catch let error as CancellationError {
            throw error
        } catch is DatabaseError {
            throw StorageError.tagsUnavailable
        } catch {
            throw StorageError(error)
        }
    }
}
