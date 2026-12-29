import Foundation

/// The folders of an archive, built from its flat list of entries.
public struct ArchiveTree: Sendable {
    public struct Node: Identifiable, Hashable, Sendable {
        /// An archive can hold the same path twice, so a path would not be unique.
        public let id: Int
        public let name: String
        public let isFolder: Bool
        /// For a folder: of everything inside.
        public fileprivate(set) var size: Int64
        public fileprivate(set) var modified: Date?
        public fileprivate(set) var isProtected: Bool
        fileprivate var entry: Int?
        fileprivate let parent: Int?
        fileprivate var children: [Int] = []
    }

    /// Entries that are never extracted: links, and paths that could lead out of the target folder.
    public private(set) var rejected: [ArchiveEntry] = []
    public private(set) var fileCount = 0
    private let entries: [ArchiveEntry]
    private var nodes: [Node] = []
    private var top: [Int] = []

    public init() {
        entries = []
    }

    public init(_ entries: [ArchiveEntry], limit: Int = ArchiveLimits.maximumNodes) throws {
        self.entries = entries
        var folders: [Folder: Int] = [:]
        for index in entries.indices {
            try Task.checkCancellation()
            guard nodes.count < limit else { throw ArchiveError.tooManyFiles }
            let entry = entries[index]
            guard entry.kind != .link, let path = try? EntryPath(entry.path) else {
                rejected.append(entry)
                continue
            }
            var parent: Int?
            for name in path.components.dropLast() { parent = folder(name, in: parent, &folders) }
            let name = path.components[path.components.count - 1]
            if entry.kind == .folder {
                let id = folder(name, in: parent, &folders)
                nodes[id].entry = index
                nodes[id].modified = entry.modified
            } else {
                add(Node(
                    id: nodes.count, name: name, isFolder: false, size: entry.size, modified: entry.modified,
                    isProtected: entry.protection != .none, entry: index, parent: parent
                ))
            }
        }
        // Children always stand behind their parents, so one pass from the end adds everything up.
        for index in nodes.indices.reversed() {
            guard let parent = nodes[index].parent else { continue }
            nodes[parent].size = nodes[parent].size.addingWithoutOverflow(nodes[index].size)
            if nodes[index].isProtected { nodes[parent].isProtected = true }
        }
    }

    public var isEmpty: Bool { nodes.isEmpty }
    public var size: Int64 { top.reduce(0) { $0.addingWithoutOverflow(nodes[$1].size) } }
    /// Whether at least one file needs a password.
    public var isProtected: Bool { top.contains { nodes[$0].isProtected } }

    /// The content of a folder, or the top level.
    public func children(of folder: Node.ID?) -> [Node] {
        let ids = folder.map { nodes.indices.contains($0) ? nodes[$0].children : [] } ?? top
        return ids.map { nodes[$0] }
    }

    public func node(_ id: Node.ID) -> Node? {
        nodes.indices.contains(id) ? nodes[id] : nil
    }

    /// The names of the folders that lead to a node.
    public func path(to id: Node.ID) -> [String] {
        guard let node = node(id) else { return [] }
        return (node.parent.map(path) ?? []) + [node.name]
    }

    /// Everything that belongs to these files and folders, in the order of the archive.
    public func entries(in ids: some Sequence<Node.ID>) -> [ArchiveEntry] {
        var found = Set<Int>()
        var open = ids.filter(nodes.indices.contains)
        while let id = open.popLast() {
            if let entry = nodes[id].entry { found.insert(entry) }
            open += nodes[id].children
        }
        return found.sorted().map { entries[$0] }
    }

    public var allEntries: [ArchiveEntry] { entries(in: top) }

    // MARK: Building

    private struct Folder: Hashable {
        let parent: Int?
        let name: String
    }

    private mutating func folder(_ name: String, in parent: Int?, _ folders: inout [Folder: Int]) -> Int {
        let key = Folder(parent: parent, name: name)
        if let known = folders[key] { return known }
        let id = nodes.count
        folders[key] = id
        add(Node(
            id: id, name: name, isFolder: true, size: 0, modified: nil, isProtected: false, entry: nil, parent: parent
        ))
        return id
    }

    private mutating func add(_ node: Node) {
        nodes.append(node)
        if !node.isFolder { fileCount += 1 }
        if let parent = node.parent {
            nodes[parent].children.append(node.id)
        } else {
            top.append(node.id)
        }
    }
}
