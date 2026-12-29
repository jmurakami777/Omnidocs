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

    private(set) var visibleLines: [Line] = []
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

    var isLoaded: Bool { lines != nil }
    var isEmpty: Bool { lines?.isEmpty == true }

    func show(_ nodes: [ArchiveTree.Node]) {
        lines = nodes.map(Line.init)
        stopSelecting()
    }

    private func arrange() {
        visibleLines = order.sorted(FileFilter(text: text).matching(lines ?? [], by: \.file), by: \.file)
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
