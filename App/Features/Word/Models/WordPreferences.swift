import Foundation
import Observation

/// How the user likes to work with Word files. The same for all files and windows.
@MainActor
@Observable
final class WordPreferences {
    private static let authorKey = "wordAuthor", paperKey = "wordPaper"

    /// The name beside the user's comments. Everybody who gets the file can read it.
    var author: String {
        didSet { store.set(author, forKey: Self.authorKey) }
    }
    /// With the width and the margins of the page, or as wide as the screen.
    var isPaper: Bool {
        didSet { store.set(isPaper, forKey: Self.paperKey) }
    }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        author = store.string(forKey: Self.authorKey) ?? ""
        isPaper = store.bool(forKey: Self.paperKey)
    }
}
