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

    let source: Source
    private(set) var state = State.loading
    private(set) var visibleItems: [FileItem] = []
    private(set) var selection: Set<FilePath> = []
    private(set) var isSelecting = false

    var order: FileOrder {
        didSet { arrange() }
    }
    var filter = FileFilter() {
        didSet { arrange() }
    }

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
        selection.formIntersection(items.map(\.path))
    }

    private func arrange() {
        let items = items, filter = filter, order = hasFixedOrder ? nil : order
        arranger.arrange(items.count) {
            let matching = filter.matching(items)
            return order?.sorted(matching) ?? matching
        } show: { [weak self] in
            self?.visibleItems = $0
        }
    }

    // MARK: Selection

    var selectedItems: [FileItem] { visibleItems.filter { selection.contains($0.path) } }
    var isEverythingSelected: Bool { !visibleItems.isEmpty && selectedItems.count == visibleItems.count }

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
        selection = isEverythingSelected ? [] : Set(visibleItems.map(\.path))
    }
}
