import Foundation
import Observation
import StorageCore

/// The files in one folder or collection, as the user wants to see them, and which of them are selected.
@MainActor
@Observable
final class FolderModel {
    enum Source: Hashable {
        case folder(FilePath)
        case collection(FileCollection)
    }

    enum State: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    /// Where to look for what the user types.
    enum Scope: Hashable {
        case folder
        case everywhere
    }

    struct SearchRequest: Hashable {
        let text: String
        /// Nil for everything the user can see.
        let folder: FilePath?
    }

    /// So long nothing starts while the user is typing.
    static let typingPause = Duration.milliseconds(250)

    let source: Source
    private(set) var state = State.loading
    private(set) var visibleItems: [FileItem] = []
    /// A long list takes a moment. Until then `visibleItems` is what was there before.
    private(set) var isArranging = false
    private(set) var selection: Set<FilePath> = []
    private(set) var isSelecting = false

    var order: FileOrder {
        didSet { arrange() }
    }
    var filter = FileFilter() {
        didSet { arrange() }
    }
    var scope = Scope.folder

    /// Files from other folders, and files with the typed words in their text.
    private(set) var found: [SearchHit] = []
    private(set) var results: SearchResults? {
        didSet { updateFound() }
    }
    private(set) var searchProblem: String?

    private var items: [FileItem] = [] {
        didSet { arrange() }
    }
    private let library: any FileLibrary
    private let arranger = ListArranger<FileItem>()

    init(source: Source, library: any FileLibrary, order: FileOrder = FileOrder()) {
        self.source = source
        self.library = library
        self.order = order
    }

    /// Nil for a collection, because new files cannot go there.
    var folder: FilePath? {
        if case .folder(let path) = source { path } else { nil }
    }

    /// The user chose the order of a folder, but recent files only make sense with the newest first.
    var hasFixedOrder: Bool { source == .collection(.recents) }

    var isEmpty: Bool { state == .loaded && items.isEmpty }
    var kinds: [FileKind] { FileKind.allCases.filter { kind in items.contains { $0.kind == kind } } }

    // MARK: Loading

    /// Keeps the list up to date for as long as the screen is visible.
    func follow() async {
        let updates = await library.updates(in: folder)
        await load()
        for await _ in updates { await load() }
    }

    func load() async {
        do {
            items = switch source {
            case .folder(let path): try await library.items(in: path)
            case .collection(let collection): try await library.items(in: collection)
            }
            state = .loaded
        } catch is CancellationError {
            return
        } catch {
            items = []
            state = .failed(error.localizedDescription)
        }
        selection.formIntersection(items.map(\.path) + found.map(\.item.path))
    }

    private func arrange() {
        let items = items, filter = filter, order = hasFixedOrder ? nil : order
        let isReady = arranger.arrange(items.count) {
            let matching = filter.matching(items)
            return order?.sorted(matching) ?? matching
        } show: { [weak self] in
            self?.visibleItems = $0
            self?.isArranging = false
            self?.updateFound()
        }
        isArranging = !isReady
    }

    // MARK: Search

    /// Nil while nothing is typed. In a collection typing only filters the names.
    var request: SearchRequest? {
        guard let folder, !SearchQuery(filter.text).isEmpty else { return nil }
        return SearchRequest(text: filter.text, folder: scope == .folder ? folder : nil)
    }

    var isSearching: Bool { request != nil }
    var hasFoundNothing: Bool {
        results?.isComplete == true && visibleItems.isEmpty && found.isEmpty && !isArranging
    }

    /// Runs until the user types something else. The list grows while texts are being read.
    func search() async {
        searchProblem = nil
        results = nil
        guard let request else { return }
        do {
            try await Task.sleep(for: Self.typingPause)
            for try await results in library.search(for: request.text, in: request.folder) { self.results = results }
        } catch is CancellationError {
            return
        } catch {
            searchProblem = error.localizedDescription
        }
    }

    /// Without the files that are in the list already. The other filters count for found files, too.
    private func updateFound() {
        guard let results else {
            found = []
            return
        }
        let listed = Set(visibleItems.map(\.path))
        var others = filter
        others.text = ""
        found = others.matching(results.hits, by: \.item).filter { !listed.contains($0.item.path) }
    }

    // MARK: Selection

    private var listedItems: [FileItem] { visibleItems + found.map(\.item) }
    var selectedItems: [FileItem] { listedItems.filter { selection.contains($0.path) } }
    var isEverythingSelected: Bool { !listedItems.isEmpty && selectedItems.count == listedItems.count }

    func startSelecting(_ item: FileItem? = nil) {
        isSelecting = true
        selection = item.map { [$0.path] } ?? []
    }

    func stopSelecting() {
        isSelecting = false
        selection = []
    }

    func toggle(_ item: FileItem) {
        if selection.remove(item.path) == nil { selection.insert(item.path) }
    }

    func toggleEverything() {
        selection = isEverythingSelected ? [] : Set(listedItems.map(\.path))
    }
}
