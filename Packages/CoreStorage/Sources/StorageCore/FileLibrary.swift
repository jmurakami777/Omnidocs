import Foundation

/// A folder or file outside the app that the user gave access to.
public struct OutsidePlace: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let isFolder: Bool

    public init(id: UUID, name: String, isFolder: Bool) {
        self.id = id
        self.name = name
        self.isFolder = isFolder
    }

    /// A folder is the root of its place. A single file is the only item in its place.
    public var path: FilePath { FilePath(.outside(id), isFolder ? [] : [name]) }
}

/// Lists that collect files from all folders.
public enum FileCollection: Hashable, Sendable {
    case recents
    case favourites
    case tag(Tag.ID)
}

/// Everything the screens need from the file storage. The screens never see a database or a folder watcher.
public protocol FileLibrary: Sendable {
    func items(in folder: FilePath) async throws -> [FileItem]
    func items(in collection: FileCollection) async throws -> [FileItem]
    func item(at path: FilePath) async throws -> FileItem
    /// The file on disk, with access already granted. Waits for the download if it is in the cloud.
    func url(for path: FilePath) async throws -> URL
    /// Sends a value whenever files, tags or places may have changed.
    func updates(in folder: FilePath?) async -> AsyncStream<Void>
    /// Looks for changes that other apps made while OmniDocs was in the background.
    func refresh() async throws
    /// Files in `folder` and below, or everywhere, whose names and texts contain all words. Sends the results
    /// again while files are still being read and whenever something has changed, until the search is over.
    func search(
        for text: String, in folder: FilePath?, filter: FileFilter
    ) -> AsyncThrowingStream<SearchResults, any Error>

    func createFolder(named name: String, in folder: FilePath) async throws -> FilePath
    func rename(_ path: FilePath, to name: String) async throws -> FilePath
    func duplicate(_ paths: [FilePath]) async throws
    func move(_ paths: [FilePath], to folder: FilePath) async throws
    func copy(_ paths: [FilePath], to folder: FilePath) async throws
    /// Copies files from other apps. Files in the system's own drop folder are moved instead.
    func add(_ files: [URL], to folder: FilePath) async throws -> [FilePath]
    /// Copies a file from another app into any folder on this device. Waits for the download if it is in the cloud.
    func fetch(_ file: URL, into folder: URL) async throws -> URL
    /// Where a file is that another app opened with OmniDocs. It stays in its place, unless iOS sent a copy.
    func receive(_ file: URL) async throws -> FilePath
    /// Makes something new out of sight and shows it when all of it is complete. `work` gets an empty folder
    /// and returns what of its content belongs into `folder`. A name that is taken gets a number.
    func create(
        in folder: FilePath, _ work: @escaping @Sendable (URL) async throws -> [URL]
    ) async throws -> [FilePath]
    /// What a file is like now. Saving makes it different, also in another app.
    func state(of path: FilePath) async throws -> ItemState
    /// Puts a new version in the place of a file, at once or not at all. Tags and favourites stay. `work` gets an
    /// empty folder and returns the new version.
    /// - Parameter state: what the file was like when it was read. If it is different now, nothing happens except
    ///   `StorageError.savedElsewhere`. Nil replaces the file in any case.
    func replace(
        _ path: FilePath, expecting state: ItemState?, _ work: @escaping @Sendable (URL) async throws -> URL
    ) async throws -> ItemState
    /// What a screen has remembered about a file, such as the open page. It stays when the file moves.
    func memory(of path: FilePath) async throws -> Data?
    func remember(_ memory: Data?, for path: FilePath) async throws
    /// In bytes, or nil if the place does not tell.
    func freeSpace(in folder: FilePath) async -> Int64?

    func trash() async throws -> [TrashedItem]
    func moveToTrash(_ paths: [FilePath]) async throws
    func restore(_ items: [TrashedItem]) async throws
    func deleteForever(_ items: [TrashedItem]) async throws

    func tags() async throws -> [Tag]
    func createTag(named name: String, color: TagColor) async throws -> Tag
    func update(_ tag: Tag) async throws
    func delete(_ tag: Tag) async throws
    func setTag(_ tag: Tag, on paths: [FilePath], isOn: Bool) async throws
    func setFavourite(_ isFavourite: Bool, for paths: [FilePath]) async throws
    func markOpened(_ path: FilePath) async throws

    func places() async throws -> [OutsidePlace]
    /// Remembers a folder or file outside the app and returns its path. What is in the workspace anyway
    /// keeps the path it has there.
    func addPlace(_ url: URL) async throws -> FilePath
    func removePlace(_ id: OutsidePlace.ID) async throws
}
