import Foundation

/// Copies that a crash or a sudden end of the app left behind.
enum TemporaryFiles {
    /// iOS puts files here that it hands over to the app, also while the app starts.
    private static let inboxEnding = "-Inbox"

    /// Looks before anything new is created, then deletes in the background.
    static func removeLeftovers() {
        let folder = FileManager.default.temporaryDirectory
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        Task.detached(priority: .background) {
            for name in leftovers where !name.hasSuffix(inboxEnding) {
                try? FileManager.default.removeItem(at: folder.appending(path: name))
            }
        }
    }
}
