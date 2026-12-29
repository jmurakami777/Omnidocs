import Foundation

/// Files that exist only as long as somebody holds this object, such as a preview from an archive.
final class TemporaryCopy: Hashable, Sendable {
    let items: [URL]
    private let folder: URL

    /// `fill` puts the files into an empty folder and returns those that matter.
    init(_ fill: @Sendable (URL) async throws -> [URL]) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: TemporaryCopy.attributes
        )
        do {
            items = try await fill(folder)
        } catch {
            TemporaryCopy.remove(folder)
            throw error
        }
        self.folder = folder
    }

    deinit {
        TemporaryCopy.remove(folder)
    }

    static func == (left: TemporaryCopy, right: TemporaryCopy) -> Bool { left === right }

    func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }

    /// Nobody can read these files while the device is locked.
    private static var attributes: [FileAttributeKey: Any]? {
        #if canImport(Darwin)
        return [.protectionKey: FileProtectionType.complete]
        #else
        return nil
        #endif
    }

    private static func remove(_ folder: URL) {
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: folder) }
    }
}
