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

    private static let layoutKey = "pdfLayout", paperKey = "pdfPaper", stylesKey = "pdfStyles"
    private static let languagesKey = "pdfLanguages"

    var layout: Layout {
        didSet { store.set(layout.rawValue, forKey: Self.layoutKey) }
    }
    var paper: Paper {
        didSet { store.set(paper.rawValue, forKey: Self.paperKey) }
    }
    /// In which scanned text is recognized, such as "ko-KR". Without any, iOS finds out by itself.
    var languages: [String] {
        didSet { store.set(languages, forKey: Self.languagesKey) }
    }

    /// Colour and size that the user has chosen, by the name of the tool.
    private var styles: [String: PDFTool.Style]
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        layout = store.string(forKey: Self.layoutKey).flatMap(Layout.init) ?? .continuous
        paper = store.string(forKey: Self.paperKey).flatMap(Paper.init) ?? .original
        languages = store.stringArray(forKey: Self.languagesKey) ?? []
        let stored = store.data(forKey: Self.stylesKey)
        styles = stored.flatMap { try? JSONDecoder().decode([String: PDFTool.Style].self, from: $0) } ?? [:]
    }

    func style(of tool: PDFTool) -> PDFTool.Style { styles[tool.rawValue] ?? tool.defaultStyle }

    func setStyle(_ style: PDFTool.Style, of tool: PDFTool) {
        styles[tool.rawValue] = style
        store.set(try? JSONEncoder().encode(styles), forKey: Self.stylesKey)
    }
}
