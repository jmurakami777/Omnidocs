import Foundation
import StorageCore

/// For screens that change files.
extension Library {
    public func fetch(_ file: URL, into folder: URL) async throws -> URL {
        // This can take long, so it gets a worker of its own.
        try await FileWorker().run {
            try file.withAccess {
                try Coordination.download(file)
                return try Coordination.reading(file) { try FileOperations.copy($0, into: folder) }
            }
        }
    }

    public func state(of path: FilePath) async throws -> ItemState {
        try await reader.run { [locations] in try FolderListing.state(of: locations.url(of: path)) }
    }

    public func replace(
        _ path: FilePath, expecting state: ItemState?, _ work: @escaping @Sendable (URL) async throws -> URL
    ) async throws -> ItemState {
        let file = try await location(of: path)
        let workFolder = try await FileWorker().run { try WorkFolder(for: file) }
        defer { workFolder.remove() }
        let new = try await work(workFolder.url)
        try Task.checkCancellation()
        return try await change { [markStore] in
            try Coordination.replacing(file) { file in
                let current = try FolderListing.state(of: file)
                guard state == nil || state == current else { throw StorageError.savedElsewhere(path.name) }
                try FileOperations.replace(file, with: new)
            }
            guard let entry = FolderListing.entry(at: file) else { throw StorageError.notFound(path.name) }
            try markStore.update(path, to: entry)
            return try FolderListing.state(of: file)
        }
    }

    public func memory(of path: FilePath) async throws -> Data? {
        try await reader.run { [markStore] in try markStore.memory(of: path) }
    }

    /// No list shows it, so none has to be read again.
    public func remember(_ memory: Data?, for path: FilePath) async throws {
        try await writer.run { [self] in
            guard let entry = try entries([path])[path] else { return }
            try markStore.remember(memory, for: path, entry)
        }
    }
}
