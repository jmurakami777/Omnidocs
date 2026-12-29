import Foundation
import Observation
import StorageCore

@MainActor
@Observable
final class TrashModel {
    private(set) var items: [TrashedItem] = []
    private(set) var isLoaded = false

    private let library: any FileLibrary
    private let report: @MainActor (any Error) -> Void

    init(library: any FileLibrary, report: @escaping @MainActor (any Error) -> Void) {
        self.library = library
        self.report = report
    }

    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }

    func follow() async {
        let updates = await library.updates(in: nil)
        await load()
        for await _ in updates { await load() }
    }

    func load() async {
        await attempt { items = try await library.trash() }
        isLoaded = true
    }

    func restore(_ items: [TrashedItem]) async {
        await attempt { try await library.restore(items) }
    }

    /// Cannot be undone. The screen asks first.
    func deleteForever(_ items: [TrashedItem]) async {
        await attempt { try await library.deleteForever(items) }
    }

    private func attempt(_ work: () async throws -> Void) async {
        do {
            try await work()
        } catch {
            report(error)
        }
    }
}
