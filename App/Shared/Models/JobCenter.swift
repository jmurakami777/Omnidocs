import Foundation
import Observation

/// Reports how much is done, from 0 to 1.
typealias ProgressHandler = @Sendable (Double) -> Void

/// Work that can take long. The job bar shows it and can stop it, whichever screen is open.
@MainActor
@Observable
final class JobCenter {
    struct Job: Identifiable, Equatable {
        let id: UUID
        let title: String
        fileprivate(set) var fraction: Double?
        /// Quick jobs are over before anyone could read their title.
        fileprivate(set) var isVisible = false
    }

    private(set) var jobs: [Job] = []
    var visibleJobs: [Job] { jobs.filter(\.isVisible) }

    @ObservationIgnored private var cancelActions: [Job.ID: @Sendable () -> Void] = [:]
    private let delay: Duration

    init(delay: Duration = .milliseconds(400)) {
        self.delay = delay
    }

    func run<Value: Sendable>(
        _ title: String, _ work: @escaping @Sendable (@escaping ProgressHandler) async throws -> Value
    ) async throws -> Value {
        let id = UUID()
        // Only the newest value counts, so a fast job cannot flood the screen with updates.
        let (fractions, continuation) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        let task = Task { try await work { continuation.yield($0) } }
        jobs.append(Job(id: id, title: title))
        cancelActions[id] = { task.cancel() }

        let display = Task {
            try await Task.sleep(for: delay)
            change(id) { $0.isVisible = true }
        }
        let progress = Task {
            for await fraction in fractions { change(id) { $0.fraction = fraction } }
        }
        defer {
            continuation.finish()
            display.cancel()
            progress.cancel()
            cancelActions[id] = nil
            jobs.removeAll { $0.id == id }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    func cancel(_ id: Job.ID) {
        cancelActions[id]?()
    }

    private func change(_ id: Job.ID, _ edit: (inout Job) -> Void) {
        guard let index = jobs.firstIndex(where: { $0.id == id }) else { return }
        edit(&jobs[index])
    }
}
