import Foundation

/// A temporary folder on the same volume as the target. Slow work happens in here, so that the last
/// step is one quick move and nobody ever sees a half-finished file.
public struct WorkFolder: Sendable {
    private static let hiddenPrefix = ".omnidocs-"
    /// No work takes this long. The folder of a younger one can belong to another device.
    private static let longestWork: TimeInterval = 24 * 3_600

    public let url: URL

    /// - Parameter target: a folder that gets something new, or a file that is replaced.
    public init(for target: URL) throws {
        let folder = try? FileManager.default.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true
        )
        let parent = FileOperations.isFolder(target) ? target : target.deletingLastPathComponent()
        self = try folder.map(WorkFolder.init(url:)) ?? WorkFolder(hiddenIn: parent)
    }

    /// For a drive or a cloud service that offers no such folder: one inside the target that no list shows.
    public init(hiddenIn target: URL) throws {
        Self.removeLeftovers(in: target)
        url = target.appendingPathComponent(Self.hiddenPrefix + UUID().uuidString, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        } catch {
            throw StorageError(error, name: target.lastPathComponent)
        }
    }

    private init(url: URL) {
        self.url = url
    }

    /// When iOS ends the app in the middle of the work, its hidden folder stays, maybe with decrypted files.
    private static func removeLeftovers(in target: URL) {
        let manager = FileManager.default
        for name in (try? manager.contentsOfDirectory(atPath: target.path)) ?? [] where name.hasPrefix(hiddenPrefix) {
            let folder = target.appendingPathComponent(name)
            let created = (try? manager.attributesOfItem(atPath: folder.path))?[.modificationDate] as? Date
            guard let created, created.timeIntervalSinceNow < -longestWork else { continue }
            try? manager.removeItem(at: folder)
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
