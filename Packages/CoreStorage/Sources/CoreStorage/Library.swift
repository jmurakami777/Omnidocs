import Foundation
import GRDB
import StorageCore

/// The file storage of the app: files on disk, tags and favourites in a database, deleted files in the trash.
public final class Library: FileLibrary {
    private static let inboxName = "Inbox"

    private let workspace: URL
    private let trashStore: TrashStore
    private let markStore: MarkStore
    private let tagStore: TagStore
    private let placeStore: PlaceStore
    private let changes = ChangeBroadcaster()
    /// Lists stay quick while the other worker is busy.
    private let reader = FileWorker()
    /// Everything that changes something goes through this one, one after the other.
    private let writer = FileWorker()

    /// `workspace` is the folder the user sees, `support` a hidden one for the database and the trash.
    /// Both must be on the same volume.
    public static func open(workspace: URL, support: URL) async throws -> Library {
        try await FileWorker().run { try Library(workspace: workspace, support: support) }
    }

    private init(workspace: URL, support: URL) throws {
        for folder in [workspace, support] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        let database = try LibraryDatabase.open(in: support)
        self.workspace = workspace
        trashStore = TrashStore(folder: support.appendingPathComponent("Trash", isDirectory: true))
        markStore = MarkStore(database: database)
        tagStore = TagStore(database: database)
        placeStore = PlaceStore(database: database)
    }

    // MARK: Lists

    public func items(in folder: FilePath) async throws -> [FileItem] {
        try await reader.run { [self] in
            try items(FolderListing.entries(in: location(folder)).map { (folder.appending($0.name), $0) })
        }
    }

    public func items(in collection: FileCollection) async throws -> [FileItem] {
        try await reader.run { [self] in
            // A file that was deleted elsewhere, or whose folder cannot be opened right now, is left out.
            try items(markStore.paths(in: collection).compactMap { path in
                guard let url = try? location(path), let entry = FolderListing.entry(at: url) else { return nil }
                return (path, entry)
            })
        }
    }

    public func url(for path: FilePath) async throws -> URL {
        // A download can take long, so it gets a worker of its own.
        try await FileWorker().run { [self] in
            let url = try location(path)
            guard path.place != .workspace else {
                guard FolderListing.entry(at: url) != nil else { throw StorageError.notFound(path.name) }
                return url
            }
            return try Coordination.reading(url) { $0 }
        }
    }

    public func updates(in folder: FilePath?) async -> AsyncStream<Void> {
        changes.stream(watching: folder.flatMap { try? location($0) })
    }

    public func refresh() async throws {
        try await change { [self] in
            let known = try markStore.known(in: .workspace)
            guard !known.isEmpty else { return }
            try markStore.apply(Reconciliation(known: known, scan: FolderListing.scan(workspace)))
        }
    }

    // MARK: Files

    public func createFolder(named name: String, in folder: FilePath) async throws -> FilePath {
        try await change { [self] in
            let created = try FileOperations.createFolder(named: name, in: location(folder))
            return folder.appending(created.lastPathComponent)
        }
    }

    public func rename(_ path: FilePath, to name: String) async throws -> FilePath {
        guard let folder = path.parent else { throw StorageError.invalidName }
        return try await change { [self] in
            let renamed = try Coordination.moving(location(path)) { try FileOperations.rename($0, to: name) }
            let target = folder.appending(renamed.lastPathComponent)
            try markStore.move(from: path, to: target)
            return target
        }
    }

    public func duplicate(_ paths: [FilePath]) async throws {
        try await each(paths) { path in
            guard let folder = path.parent else { throw StorageError.invalidName }
            _ = try await copy(location(path), to: folder)
        }
    }

    public func copy(_ paths: [FilePath], to folder: FilePath) async throws {
        try await each(paths) { path in
            try Self.refuseLoop(path, folder)
            _ = try await copy(location(path), to: folder)
        }
    }

    public func move(_ paths: [FilePath], to folder: FilePath) async throws {
        try await each(paths) { path in
            try Self.refuseLoop(path, folder)
            if folder == path.parent { return }
            if path.place == folder.place {
                try await moveWithinPlace(path, to: folder)
            } else {
                try await moveToOtherPlace(path, to: folder)
            }
        }
    }

    public func add(_ files: [URL], to folder: FilePath) async throws -> [FilePath] {
        var added: [FilePath] = []
        try await each(files) { file in
            let path = try await isInInbox(file) ? takeFromInbox(file, to: folder) : copy(file, to: folder)
            added.append(path)
        }
        return added
    }

    public func receive(_ file: URL) async throws -> FilePath {
        if isInInbox(file) { return try await takeFromInbox(file, to: FilePath()) }
        if let own = pathInWorkspace(file) { return own }
        return try await addPlace(file).path
    }

    private func pathInWorkspace(_ file: URL) -> FilePath? {
        let root = workspace.resolvingSymlinksInPath().pathComponents
        let components = file.resolvingSymlinksInPath().pathComponents
        guard components.count > root.count, components.starts(with: root) else { return nil }
        return FilePath(.workspace, Array(components.dropFirst(root.count)))
    }

    private func moveWithinPlace(_ path: FilePath, to folder: FilePath) async throws {
        try await change { [self] in
            let target = try location(folder)
            let moved = try Coordination.moving(location(path)) { try FileOperations.move($0, into: target) }
            try markStore.move(from: path, to: folder.appending(moved.lastPathComponent))
        }
    }

    private func moveToOtherPlace(_ path: FilePath, to folder: FilePath) async throws {
        // The original goes only after the copy is complete.
        let target = try await copy(location(path), to: folder)
        try await change { [self] in
            try markStore.move(from: path, to: target)
            try Coordination.deleting(location(path)) { try FileOperations.remove($0) }
        }
    }

    private static func refuseLoop(_ path: FilePath, _ folder: FilePath) throws {
        if folder == path || folder.isInside(path) { throw StorageError.movesIntoItself(path.name) }
    }

    /// Copies on a worker of its own, because this can take long, and shows the result only when it is complete.
    private func copy(_ source: URL, to folder: FilePath) async throws -> FilePath {
        let target = try location(folder)
        let work = try await FileWorker().run { try WorkFolder(for: target) }
        defer { work.remove() }
        let complete = try await FileWorker().run {
            try source.withAccess { try Coordination.reading(source) { try work.copy($0) } }
        }
        try Task.checkCancellation()
        return try await change {
            try folder.appending(FileOperations.move(complete, into: target).lastPathComponent)
        }
    }

    /// Files that another app sent with "Copy to OmniDocs". iOS puts them there and leaves them to us.
    private func isInInbox(_ file: URL) -> Bool {
        file.deletingLastPathComponent()
            .isSameFile(as: workspace.appendingPathComponent(Self.inboxName, isDirectory: true))
    }

    private func takeFromInbox(_ file: URL, to folder: FilePath) async throws -> FilePath {
        try await change { [self] in
            let moved = try FileOperations.move(file, into: location(folder))
            let inbox = file.deletingLastPathComponent()
            if try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty {
                try? FileManager.default.removeItem(at: inbox)
            }
            return folder.appending(moved.lastPathComponent)
        }
    }

    // MARK: Trash

    public func trash() async throws -> [TrashedItem] {
        try await reader.run { [self] in try trashStore.items() }
    }

    public func moveToTrash(_ paths: [FilePath]) async throws {
        try await each(paths) { path in
            // A file in the cloud has to be here before it can be kept.
            _ = try await url(for: path)
            try await change { [self] in
                let marks = try markStore.marks(inside: path)
                try Coordination.deleting(location(path)) { url in
                    _ = try trashStore.discard(url, origin: path, marks: marks)
                    if path.place != .workspace { try FileOperations.remove(url) }
                }
                try markStore.remove(path)
            }
        }
    }

    public func restore(_ items: [TrashedItem]) async throws {
        try await each(items) { item in
            try await change { [self] in
                let folder = originalFolder(of: item)
                let restored = try trashStore.restore(item, into: location(folder))
                let path = folder.appending(restored.lastPathComponent)

                var marks: [FilePath: FileMarks] = [:]
                for (old, value) in item.marks {
                    if let new = old.moved(from: item.origin, to: path) { marks[new] = value }
                }
                try markStore.restore(marks, on: entries(marks.keys))
            }
        }
    }

    public func deleteForever(_ items: [TrashedItem]) async throws {
        try await each(items) { item in
            try await change { [self] in try trashStore.delete(item) }
        }
    }

    /// Creates the folder again if it is gone. If its place is out of reach, the file goes to the workspace.
    private func originalFolder(of item: TrashedItem) -> FilePath {
        guard let folder = item.origin.parent, let url = try? location(folder) else { return FilePath() }
        if FileOperations.isFolder(url) { return folder }
        guard folder.place == .workspace,
              (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)) != nil
        else { return FilePath() }
        return folder
    }

    // MARK: Tags and favourites

    public func tags() async throws -> [Tag] {
        try await reader.run { [self] in try tagStore.all() }
    }

    public func createTag(named name: String, color: TagColor) async throws -> Tag {
        try await change { [self] in try tagStore.create(named: name, color: color) }
    }

    public func update(_ tag: Tag) async throws {
        try await change { [self] in try tagStore.update(tag) }
    }

    public func delete(_ tag: Tag) async throws {
        try await change { [self] in try tagStore.delete(tag.id) }
    }

    public func setTag(_ tag: Tag, on paths: [FilePath], isOn: Bool) async throws {
        try await change { [self] in try markStore.setTag(tag.id, on: entries(paths), isOn: isOn) }
    }

    public func setFavourite(_ isFavourite: Bool, for paths: [FilePath]) async throws {
        try await change { [self] in try markStore.setFavourite(isFavourite, for: entries(paths)) }
    }

    public func markOpened(_ path: FilePath) async throws {
        try await change { [self] in
            guard let entry = try entries([path])[path] else { throw StorageError.notFound(path.name) }
            try markStore.markOpened(path, entry)
        }
    }

    // MARK: Places

    public func places() async throws -> [OutsidePlace] {
        try await reader.run { [self] in try placeStore.all() }
    }

    public func addPlace(_ url: URL) async throws -> OutsidePlace {
        try await change { [self] in try placeStore.add(url) }
    }

    public func removePlace(_ id: OutsidePlace.ID) async throws {
        try await change { [self] in
            try markStore.remove(FilePath(.outside(id)))
            try placeStore.remove(id)
        }
    }

    // MARK: Helpers

    private func location(_ path: FilePath) throws -> URL {
        switch path.place {
        case .workspace: path.url(in: workspace)
        case .outside(let id): try path.url(in: placeStore.root(of: id))
        }
    }

    /// Files that no longer exist are left out.
    private func entries(_ paths: some Sequence<FilePath>) throws -> [FilePath: FolderEntry] {
        try paths.reduce(into: [:]) { $0[$1] = try FolderListing.entry(at: location($1)) }
    }

    private func items(_ files: [(path: FilePath, entry: FolderEntry)]) throws -> [FileItem] {
        let marks = try markStore.marks(for: files.map { $0.path })
        return try files.map { path, entry in
            let isOnDevice = try path.place == .workspace || Coordination.isDownloaded(location(path))
            return FileItem(
                path: path, kind: entry.kind, size: entry.size, modified: entry.modified, created: entry.created,
                isDownloaded: entry.isDownloaded && isOnDevice, marks: marks[path] ?? .none
            )
        }
    }

    private func change<Value: Sendable>(_ work: @Sendable () throws -> Value) async throws -> Value {
        defer { changes.send() }
        return try await writer.run(work)
    }

    /// Goes on after a failure and reports the first one at the end.
    private func each<Element>(_ elements: [Element], _ work: (Element) async throws -> Void) async throws {
        var firstError: (any Error)?
        for element in elements {
            try Task.checkCancellation()
            do {
                try await work(element)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }
}
