import Foundation
import GRDB
import StorageCore

/// The file storage of the app: files on disk, tags and favourites in a database, deleted files in the trash.
public final class Library: FileLibrary {
    private static let inboxName = "Inbox"

    private let locations: Locations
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
        trashStore = TrashStore(folder: support.appendingPathComponent("Trash", isDirectory: true))
        markStore = MarkStore(database: database)
        tagStore = TagStore(database: database)
        placeStore = PlaceStore(database: database)
        locations = Locations(workspace: workspace, places: placeStore)
    }

    // MARK: Lists

    public func items(in folder: FilePath) async throws -> [FileItem] {
        try await reader.run { [self] in
            try items(FolderListing.entries(in: locations.url(of: folder)).map { (folder.appending($0.name), $0) })
        }
    }

    public func items(in collection: FileCollection) async throws -> [FileItem] {
        try await reader.run { [self] in
            // A file that was deleted elsewhere, or whose folder cannot be opened right now, is left out.
            try items(markStore.paths(in: collection).compactMap { path in
                guard let url = try? locations.url(of: path), let entry = FolderListing.entry(at: url)
                else { return nil }
                return (path, entry)
            })
        }
    }

    public func url(for path: FilePath) async throws -> URL {
        // A download can take long, so it gets a worker of its own.
        try await FileWorker().run { [locations] in
            let url = try locations.url(of: path)
            if path.place != .workspace { try Coordination.download(url) }
            guard FolderListing.entry(at: url) != nil else { throw StorageError.notFound(path.name) }
            return url
        }
    }

    public func updates(in folder: FilePath?) async -> AsyncStream<Void> {
        var watched: URL?
        if let folder { watched = try? await location(of: folder) }
        return changes.stream(watching: watched)
    }

    public func refresh() async throws {
        try await change { [self] in try reconcile() }
    }

    /// Finds files again that another app has moved, and forgets those that are gone.
    private func reconcile() throws {
        let known = try markStore.known(in: FilePath())
        guard !known.isEmpty else { return }
        let first = try Reconciliation(known: known, scan: FolderListing.scan(locations.workspace))
        guard !first.missing.isEmpty else { return try markStore.apply(first) }
        let second = try Reconciliation(known: known, scan: FolderListing.scan(locations.workspace))
        try markStore.apply(first.confirmed(by: second))
    }

    /// Comes before anything new gets a name in this folder. Another app may just have moved the file that
    /// had the name. Its tags have to follow it first, or they would be taken for leftovers.
    private func releaseNames(in folder: FilePath) throws {
        guard folder.place == .workspace else { return }
        let url = try locations.url(of: folder)
        let names = try Set(markStore.known(in: folder).map { $0.path.components[folder.components.count] })
        if names.contains(where: { FolderListing.entry(at: url.appendingPathComponent($0)) == nil }) {
            try reconcile()
        }
    }

    // MARK: Files

    public func createFolder(named name: String, in folder: FilePath) async throws -> FilePath {
        try await addItem(to: folder) { try FileOperations.createFolder(named: name, in: $0) }
    }

    public func rename(_ path: FilePath, to name: String) async throws -> FilePath {
        try await change { [self] in
            let folder = try locations.folder(of: path)
            try releaseNames(in: folder)
            let renamed = try Coordination.moving(locations.url(of: path)) { try FileOperations.rename($0, to: name) }
            let target = folder.appending(renamed.lastPathComponent)
            try markStore.move(from: path, to: target)
            return target
        }
    }

    public func duplicate(_ paths: [FilePath]) async throws {
        try await each(paths) { path in
            let folder = try await reader.run { [locations] in try locations.folder(of: path) }
            try await copy(location(of: path), to: folder)
        }
    }

    public func copy(_ paths: [FilePath], to folder: FilePath) async throws {
        try await each(paths) { path in
            try await reader.run { [locations] in try locations.refuseLoop(path, into: folder) }
            try await copy(location(of: path), to: folder)
        }
    }

    public func move(_ paths: [FilePath], to folder: FilePath) async throws {
        try await each(paths) { path in
            guard let parent = path.parent else { throw StorageError.invalidName }
            let isThere = try await reader.run { [locations] in
                try locations.refuseLoop(path, into: folder)
                return try locations.isSame(parent, folder)
            }
            if isThere { return }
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
            let path = try await isInInbox(file) ? takeFromInbox(file, to: folder) : copy(file, to: folder).path
            added.append(path)
        }
        return added
    }

    public func receive(_ file: URL) async throws -> FilePath {
        try await isInInbox(file) ? takeFromInbox(file, to: FilePath()) : addPlace(file)
    }

    private func moveWithinPlace(_ path: FilePath, to folder: FilePath) async throws {
        try await change { [self] in
            try releaseNames(in: folder)
            let target = try locations.url(of: folder)
            let moved = try Coordination.moving(locations.url(of: path)) { try FileOperations.move($0, into: target) }
            try markStore.move(from: path, to: folder.appending(moved.lastPathComponent))
        }
    }

    /// First the copy, then the original, then the tags. Wherever this stops, the original and its tags
    /// are still together.
    private func moveToOtherPlace(_ path: FilePath, to folder: FilePath) async throws {
        let (target, state) = try await copy(location(of: path), to: folder)
        try await change { [self] in
            let copy = try locations.url(of: target)
            try Coordination.deleting(locations.url(of: path)) { original in
                guard try FolderListing.state(of: original) == state else { throw StorageError.changed(path.name) }
                guard try FolderListing.isComplete(copy, of: original) else { throw StorageError.incomplete(path.name) }
                try FileOperations.remove(original)
            }
            try markStore.move(from: path, to: target)
            try placeStore.removeFile(path.place)
        }
    }

    /// Returns the copy, and what the original was like when it was made.
    @discardableResult
    private func copy(_ source: URL, to folder: FilePath) async throws -> (path: FilePath, original: ItemState) {
        let (copies, state) = try await build(in: folder) { work in
            // This can take long, so it gets a worker of its own.
            try await FileWorker().run {
                try source.withAccess {
                    try Coordination.download(source)
                    return try Coordination.reading(source) { source in
                        let state = try FolderListing.state(of: source)
                        return try ([work.copy(source)], state)
                    }
                }
            }
        }
        guard let copy = copies.first else { throw StorageError.failed(source.lastPathComponent) }
        return (copy, state)
    }

    public func create(
        in folder: FilePath, _ work: @escaping @Sendable (URL) async throws -> [URL]
    ) async throws -> [FilePath] {
        try await build(in: folder) { try await (work($0.url), ()) }.paths
    }

    /// Slow work happens in a hidden folder. Then everything moves to its place at once, or nothing does.
    private func build<Value: Sendable>(
        in folder: FilePath, _ work: @Sendable (WorkFolder) async throws -> (items: [URL], value: Value)
    ) async throws -> (paths: [FilePath], value: Value) {
        let target = try await location(of: folder)
        let workFolder = try await FileWorker().run { try WorkFolder(for: target) }
        defer { workFolder.remove() }
        let (complete, value) = try await work(workFolder)
        try Task.checkCancellation()
        var added: [FilePath] = []
        for item in complete {
            added.append(try await addItem(to: folder) { try FileOperations.move(item, into: $0) })
        }
        return (added, value)
    }

    public func freeSpace(in folder: FilePath) async -> Int64? {
        guard let url = try? await location(of: folder) else { return nil }
        #if canImport(Darwin)
        // Counts what iOS would clear away for something the user wants.
        let key = URLResourceKey.volumeAvailableCapacityForImportantUsageKey
        let space = try? url.resourceValues(forKeys: [key]).volumeAvailableCapacityForImportantUsage
        #else
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: url.path)
        let space = (attributes?[.systemFreeSize] as? NSNumber)?.int64Value
        #endif
        // Cloud services and network drives say 0 when they do not know.
        return space.flatMap { $0 > 0 ? $0 : nil }
    }

    /// Files that another app sent with "Copy to OmniDocs". iOS puts them there and leaves them to us.
    private func isInInbox(_ file: URL) -> Bool {
        file.deletingLastPathComponent()
            .isSameFile(as: locations.workspace.appendingPathComponent(Self.inboxName, isDirectory: true))
    }

    private func takeFromInbox(_ file: URL, to folder: FilePath) async throws -> FilePath {
        try await addItem(to: folder) { target in
            let moved = try FileOperations.move(file, into: target)
            let inbox = file.deletingLastPathComponent()
            if try FileManager.default.contentsOfDirectory(atPath: inbox.path).isEmpty {
                try? FileManager.default.removeItem(at: inbox)
            }
            return moved
        }
    }

    /// `work` puts something new into the folder and returns it.
    private func addItem(to folder: FilePath, _ work: @Sendable (URL) throws -> URL) async throws -> FilePath {
        try await change { [self] in
            try releaseNames(in: folder)
            let added = try Coordination.adding(to: locations.url(of: folder), work)
            let path = folder.appending(added.lastPathComponent)
            // Tags that are still known for this name belong to a file that is gone.
            try markStore.remove(path)
            return path
        }
    }

    // MARK: Trash

    public func trash() async throws -> [TrashedItem] {
        try await reader.run { [self] in try trashStore.items() }
    }

    public func moveToTrash(_ paths: [FilePath]) async throws {
        try await each(paths) { path in
            guard !path.isRoot else { throw StorageError.invalidName }
            // A file in the cloud has to be here before it can be kept.
            let url = try await url(for: path)
            try await change { [self] in
                let marks = try markStore.marks(inside: path)
                try Coordination.deleting(url) { url in
                    _ = try trashStore.discard(url, origin: path, marks: marks)
                    if path.place != .workspace { try FileOperations.remove(url) }
                }
                try markStore.remove(path)
                try placeStore.removeFile(path.place)
            }
        }
    }

    public func restore(_ items: [TrashedItem]) async throws {
        try await each(items) { item in
            try await change { [self] in
                let folder = originalFolder(of: item)
                try releaseNames(in: folder)
                _ = try Coordination.adding(to: locations.url(of: folder)) { target in
                    try trashStore.restore(item, into: target) { restored in
                        try restoreMarks(of: item, at: folder.appending(restored.lastPathComponent))
                    }
                }
            }
        }
    }

    private func restoreMarks(of item: TrashedItem, at path: FilePath) throws {
        var marks: [FilePath: FileMarks] = [:]
        for (old, value) in item.marks {
            if let new = old.moved(from: item.origin, to: path) { marks[new] = value }
        }
        try markStore.remove(path)
        try markStore.restore(marks, on: entries(marks.keys))
    }

    public func deleteForever(_ items: [TrashedItem]) async throws {
        try await each(items) { item in
            try await change { [self] in try trashStore.delete(item) }
        }
    }

    /// Creates the folder again if it is gone. If its place is out of reach, the file goes to the workspace.
    private func originalFolder(of item: TrashedItem) -> FilePath {
        guard let folder = item.origin.parent, let url = try? locations.url(of: folder) else { return FilePath() }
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
        try await mark(paths) { [markStore] in try markStore.setTag(tag.id, on: $0, isOn: isOn) }
    }

    public func setFavourite(_ isFavourite: Bool, for paths: [FilePath]) async throws {
        try await mark(paths) { [markStore] in try markStore.setFavourite(isFavourite, for: $0) }
    }

    public func markOpened(_ path: FilePath) async throws {
        try await mark([path]) { [markStore] files in
            for (path, entry) in files { try markStore.markOpened(path, entry) }
        }
    }

    /// Changes the files that are there, then reports the first one that is not.
    private func mark(
        _ paths: [FilePath], _ work: @Sendable ([FilePath: FolderEntry]) throws -> Void
    ) async throws {
        try await change { [self] in
            let files = try entries(paths)
            try work(files)
            if let missing = paths.first(where: { files[$0] == nil }) { throw StorageError.notFound(missing.name) }
        }
    }

    // MARK: Places

    public func places() async throws -> [OutsidePlace] {
        try await reader.run { [self] in try placeStore.all() }
    }

    public func addPlace(_ url: URL) async throws -> FilePath {
        try await change { [self] in try locations.workspacePath(of: url) ?? placeStore.add(url).path }
    }

    public func removePlace(_ id: OutsidePlace.ID) async throws {
        try await change { [self] in
            try markStore.remove(FilePath(.outside(id)))
            try placeStore.remove(id)
        }
    }

    // MARK: Helpers

    private func location(of path: FilePath) async throws -> URL {
        try await reader.run { [locations] in try locations.url(of: path) }
    }

    /// Files that no longer exist are left out.
    private func entries(_ paths: some Sequence<FilePath>) throws -> [FilePath: FolderEntry] {
        try paths.reduce(into: [:]) { $0[$1] = try FolderListing.entry(at: locations.url(of: $1)) }
    }

    private func items(_ files: [(path: FilePath, entry: FolderEntry)]) throws -> [FileItem] {
        let marks = try markStore.marks(for: files.map { $0.path })
        return try files.map { path, entry in
            let isOnDevice = try path.place == .workspace || Coordination.isDownloaded(locations.url(of: path))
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
