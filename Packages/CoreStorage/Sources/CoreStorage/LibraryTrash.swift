import Foundation
import StorageCore

/// Deleted files, and the way back.
extension Library {
    public func trash() async throws -> [TrashedItem] {
        try await reader.run { [self] in try trashStore.items() }
    }

    public func moveToTrash(_ paths: [FilePath]) async throws {
        try await paths.each { path in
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
                // The text of a deleted file must not stay in the index.
                try? indexer.index.remove(path)
            }
        }
    }

    public func restore(_ items: [TrashedItem]) async throws {
        try await items.each { item in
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
        try await items.each { item in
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
}
