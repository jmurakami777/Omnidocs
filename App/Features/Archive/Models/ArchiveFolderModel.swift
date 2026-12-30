import ArchiveCore
import Observation
import StorageCore

/// One folder of an archive, as the user wants to see it, and which of its items are selected.
@MainActor
@Observable
final class ArchiveFolderModel {
    struct Line: Identifiable, Hashable {
        let node: ArchiveTree.Node
        /// The same in the form that every file list shows.
        let file: FileItem

        var id: ArchiveTree.Node.ID { node.id }

        init(_ node: ArchiveTree.Node) {
            self.node = node
            let kind = node.isFolder ? .folder : FileKind(fileExtension: FileName.split(node.name).fileExtension)
            file = FileItem(
                path: FilePath(.workspace, [node.name]), kind: kind, size: node.size, modified: node.modified
            )
        }
    }

    /// Longer lists make scrolling and selecting slow.
    static let maximumLines = 10_000

    private(set) var visibleLines: [Line] = []
    /// A long list takes a moment. Until then `visibleLines` is what was there before.
    private(set) var isArranging = false
    /// How many more there are than the screen shows.
    private(set) var hiddenCount = 0
    private(set) var selection: Set<Line.ID> = []
    private(set) var isSelecting = false

    var order = FileOrder() {
        didSet { arrange() }
    }
    var text = "" {
        didSet { arrange() }
    }
    private var lines: [Line]? {
        didSet { arrange() }
    }
    private let arranger = ListArranger<Line>()

    var isLoaded: Bool { lines != nil }
    var isEmpty: Bool { lines?.isEmpty == true }

    func show(_ nodes: [ArchiveTree.Node]) async {
        lines = await Self.lines(for: nodes)
        stopSelecting()
    }

    /// Not on the main actor, because a folder can hold very many files.
    private nonisolated static func lines(for nodes: [ArchiveTree.Node]) async -> [Line] {
        nodes.map(Line.init)
    }

    private func arrange() {
        let lines = lines ?? [], order = order, filter = FileFilter(text: text)
        let isReady = arranger.arrange(lines.count) {
            order.sorted(filter.matching(lines, by: \.file), by: \.file)
        } show: { [weak self] in
            self?.visibleLines = Array($0.prefix(Self.maximumLines))
            self?.hiddenCount = max(0, $0.count - Self.maximumLines)
            self?.isArranging = false
        }
        isArranging = !isReady
    }

    // MARK: Selection

    var selectedNodes: [ArchiveTree.Node] { visibleLines.filter { selection.contains($0.id) }.map(\.node) }
    var isEverythingSelected: Bool { !visibleLines.isEmpty && selectedNodes.count == visibleLines.count }

    func startSelecting(_ line: Line? = nil) {
        isSelecting = true
        selection = line.map { [$0.id] } ?? []
    }

    func stopSelecting() {
        isSelecting = false
        selection = []
    }

    func toggle(_ line: Line) {
        if selection.remove(line.id) == nil { selection.insert(line.id) }
    }

    func toggleEverything() {
        selection = isEverythingSelected ? [] : Set(visibleLines.map(\.id))
    }
}
