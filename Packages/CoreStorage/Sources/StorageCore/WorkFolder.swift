import Foundation

/// A temporary folder on the same volume as the target. Slow work happens in here, so that the last
/// step is one quick move and nobody ever sees a half-finished file.
public struct WorkFolder: Sendable {
    public let url: URL

    public init(for target: URL) throws {
        let manager = FileManager.default
        let folder = try? manager.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true
        )
        if let folder {
            url = folder
            return
        }
        // A drive or a cloud service may not offer one. Then the last step is a copy.
        url = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try manager.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw StorageError(error, name: target.lastPathComponent)
        }
    }

    /// Returns a copy that has everything the original has, or throws.
    public func copy(_ item: URL) throws -> URL {
        let copy = url.appendingPathComponent(item.lastPathComponent)
        do {
            try Self.copyAll(item, to: copy)
        } catch {
            throw StorageError(error, name: item.lastPathComponent)
        }
        try Task.checkCancellation()
        guard try FolderListing.isComplete(copy, of: item) else {
            throw StorageError.incomplete(item.lastPathComponent)
        }
        return copy
    }

    private static func copyAll(_ item: URL, to copy: URL) throws {
        let manager = FileManager()
        #if canImport(Darwin)
        let stopper = CopyStopper()
        manager.delegate = stopper
        defer { withExtendedLifetime(stopper) {} }
        #endif
        try manager.copyItem(at: item, to: copy)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

#if canImport(Darwin)
/// Lets the user stop a long copy between two files.
private final class CopyStopper: NSObject, FileManagerDelegate {
    func fileManager(_ fileManager: FileManager, shouldCopyItemAt source: URL, to target: URL) -> Bool {
        !Task.isCancelled
    }
}
#endif
