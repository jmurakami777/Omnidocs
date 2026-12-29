import Foundation
import Observation

/// How the user likes to read PDF files. The same for all files and windows.
@MainActor
@Observable
final class PDFPreferences {
    enum Layout: String, CaseIterable, Identifiable {
        case continuous, onePage, twoPages

        var id: Self { self }

        var title: String {
            switch self {
            case .continuous: "Continuous"
            case .onePage: "Page by page"
            case .twoPages: "Two pages"
            }
        }
    }

    enum Paper: String, CaseIterable, Identifiable {
        case original, followsSystem, dark

        var id: Self { self }

        var title: String {
            switch self {
            case .original: "Original colours"
            case .followsSystem: "Dark in dark mode"
            case .dark: "Always dark"
            }
        }

        func isInverted(inDarkMode isDarkMode: Bool) -> Bool {
            switch self {
            case .original: false
            case .followsSystem: isDarkMode
            case .dark: true
            }
        }
    }

    private static let layoutKey = "pdfLayout", paperKey = "pdfPaper"

    var layout: Layout {
        didSet { store.set(layout.rawValue, forKey: Self.layoutKey) }
    }
    var paper: Paper {
        didSet { store.set(paper.rawValue, forKey: Self.paperKey) }
    }

    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        layout = store.string(forKey: Self.layoutKey).flatMap(Layout.init) ?? .continuous
        paper = store.string(forKey: Self.paperKey).flatMap(Paper.init) ?? .original
    }
}
