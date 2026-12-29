import Foundation
import StorageCore

/// Where iOS puts files that another app sends with "Copy to OmniDocs". It leaves them to us.
struct Inbox: Sendable {
    let folder: URL

    init(in workspace: URL) {
        folder = workspace.appendingPathComponent("Inbox", isDirectory: true)
    }

    func contains(_ file: URL) -> Bool {
        file.deletingLastPathComponent().isSameFile(as: folder)
    }

    /// The folder goes away with its last file.
    func move(_ file: URL, into target: URL) throws -> URL {
        let moved = try FileOperations.move(file, into: target)
        let left = try? FileManager.default.contentsOfDirectory(atPath: folder.path)
        if left?.isEmpty == true { try? FileManager.default.removeItem(at: folder) }
        return moved
    }
}
