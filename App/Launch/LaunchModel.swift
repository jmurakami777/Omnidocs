import ArchiveCore
import Foundation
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
    private let archives: any ArchiveTools
    private let pdf: PDFServices
    private let signatures: URL
    private let open: @Sendable () async throws -> any FileLibrary

    init(
        archives: any ArchiveTools, pdf: PDFServices, signatures: URL,
        open: @escaping @Sendable () async throws -> any FileLibrary
    ) {
        self.archives = archives
        self.pdf = pdf
        self.signatures = signatures
        self.open = open
        Task { await start() }
    }

    func start() async {
        state = .opening
        do {
            let library = try await open()
            state = .ready(AppServices(library: library, archives: archives, pdf: pdf, signatures: signatures))
        } catch {
            Logger.app.error("The file storage did not open: \(error)")
            state = .failed(error.localizedDescription)
        }
    }
}

extension Logger {
    static let app = Logger(subsystem: "com.omnidocs.app", category: "app")
}
