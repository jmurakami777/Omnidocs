import Foundation

public struct TrashedItem: Identifiable, Equatable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let origin: FilePath
    public let deleted: Date
    public let isFolder: Bool
    public let size: Int64
    /// Tags and favourites of the item and, for a folder, of everything inside it.
    public let marks: [FilePath: FileMarks]
}

/// Deleted files stay here until the user removes them for good.
///
/// Every item has its own folder with a description next to it, so nothing is lost if the database is.
public struct TrashStore: Sendable {
    private static let descriptionName = "info.json"
    private static let contentName = "content"

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// An item from outside the app is only copied. The caller removes the original once the copy is
    /// complete, and if that fails halfway, the copy is still here.
    public func discard(
        _ item: URL, origin: FilePath, marks: [FilePath: FileMarks] = [:], now: Date = .now
    ) throws -> TrashedItem {
        guard let entry = FolderListing.entry(at: item) else { throw StorageError.notFound(item.lastPathComponent) }
        let size = try entry.isFolder ? FolderListing.scan(item).totalSize : entry.size
        let trashed = TrashedItem(
            id: UUID(), name: item.lastPathComponent, origin: origin, deleted: now,
            isFolder: entry.isFolder, size: size, marks: marks
        )
        let bin = bin(of: trashed.id)
        let content = bin.appendingPathComponent(Self.contentName, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: content, withIntermediateDirectories: true)
            try JSONEncoder().encode(trashed).write(to: bin.appendingPathComponent(Self.descriptionName))
            _ = try origin.place == .workspace
                ? FileOperations.move(item, into: content)
                : FileOperations.copy(item, into: content)
            return trashed
        } catch {
            try? FileManager.default.removeItem(at: bin)
            throw error is CancellationError ? error : StorageError(error, name: trashed.name)
        }
    }

    /// Newest first.
    public func items() throws -> [TrashedItem] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .compactMap(UUID.init(uuidString:))
            .compactMap(item)
            .sorted { $0.deleted > $1.deleted }
    }

    /// `finish` gives the file its tags back. If that fails, the file returns to the trash, where the tags still are.
    public func restore(
        _ item: TrashedItem, into target: URL, finish: (URL) throws -> Void = { _ in }
    ) throws -> URL {
        guard let content = content(of: item.id) else { throw StorageError.notFound(item.name) }
        let isMoved = item.origin.place == .workspace
        let restored = try isMoved
            ? FileOperations.move(content, into: target)
            : FileOperations.copy(content, into: target)
        do {
            try finish(restored)
        } catch {
            if isMoved {
                try? FileManager.default.moveItem(at: restored, to: content)
            } else {
                try? FileManager.default.removeItem(at: restored)
            }
            throw error
        }
        // The file is back. An empty leftover is not shown and does no harm.
        try? FileManager.default.removeItem(at: bin(of: item.id))
        return restored
    }

    /// Removes the item for good.
    public func delete(_ item: TrashedItem) throws {
        try FileOperations.remove(bin(of: item.id))
    }

    private func bin(of id: UUID) -> URL {
        folder.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    private func content(of id: UUID) -> URL? {
        let content = bin(of: id).appendingPathComponent(Self.contentName, isDirectory: true)
        let names = try? FileManager.default.contentsOfDirectory(atPath: content.path)
        return names?.first.map { content.appendingPathComponent($0) }
    }

    /// If the description is unreadable, the file is still offered, under its own name.
    private func item(_ id: UUID) -> TrashedItem? {
        guard let content = content(of: id) else { return nil }
        let description = bin(of: id).appendingPathComponent(Self.descriptionName)
        if let data = try? Data(contentsOf: description),
           let item = try? JSONDecoder().decode(TrashedItem.self, from: data), item.id == id {
            return item
        }
        let entry = FolderListing.entry(at: content)
        return TrashedItem(
            id: id, name: content.lastPathComponent, origin: FilePath().appending(content.lastPathComponent),
            deleted: entry?.modified ?? .distantPast, isFolder: entry?.isFolder ?? false,
            size: entry?.size ?? 0, marks: [:]
        )
    }
}
