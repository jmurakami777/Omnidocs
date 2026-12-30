import Foundation
import Observation
import StorageCore

/// How the user likes to see files. The same in every folder and window.
@MainActor
@Observable
final class HubPreferences {
    private static let orderKey = "fileOrder"
    private static let gridKey = "showsGrid"

    var order: FileOrder {
        didSet { store.set(try? JSONEncoder().encode(order), forKey: Self.orderKey) }
    }
    var showsGrid: Bool {
        didSet { store.set(showsGrid, forKey: Self.gridKey) }
    }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        let saved = store.data(forKey: Self.orderKey)
        order = saved.flatMap { try? JSONDecoder().decode(FileOrder.self, from: $0) } ?? FileOrder()
        showsGrid = store.bool(forKey: Self.gridKey)
    }
}
