import Observation
import OSLog
import StorageCore

/// Opens the file storage in the background, so that the first screen is there at once.
@MainActor
@Observable
final class LaunchModel {
    enum State {
        case opening
        case ready(AppServices)
        case failed(String)
    }

    private(set) var state = State.opening
    private let open: @Sendable () async throws -> any FileLibrary

    init(open: @escaping @Sendable () async throws -> any FileLibrary) {
        self.open = open
        Task { await start() }
    }

    func start() async {
        state = .opening
        do {
            state = .ready(AppServices(library: try await open()))
        } catch {
            Logger.app.error("The file storage did not open: \(error)")
            state = .failed(error.localizedDescription)
        }
    }
}

extension Logger {
    static let app = Logger(subsystem: "com.omnidocs.app", category: "app")
}
