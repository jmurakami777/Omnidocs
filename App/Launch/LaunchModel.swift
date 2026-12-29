import ArchiveCore
import Observation
import OSLog
import PDFCore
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
    private let archives: any ArchiveTools
    private let pdf: any PDFTools
    private let open: @Sendable () async throws -> any FileLibrary

    init(
        archives: any ArchiveTools, pdf: any PDFTools,
        open: @escaping @Sendable () async throws -> any FileLibrary
    ) {
        self.archives = archives
        self.pdf = pdf
        self.open = open
        Task { await start() }
    }

    func start() async {
        state = .opening
        do {
            state = .ready(AppServices(library: try await open(), archives: archives, pdf: pdf))
        } catch {
            Logger.app.error("The file storage did not open: \(error)")
            state = .failed(error.localizedDescription)
        }
    }
}

extension Logger {
    static let app = Logger(subsystem: "com.omnidocs.app", category: "app")
}
