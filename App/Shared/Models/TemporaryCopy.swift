import Foundation

/// Files that exist only as long as somebody holds this object, such as a preview from an archive.
final class TemporaryCopy: Hashable, Sendable {
    let items: [URL]
    private let folder: URL

    /// `fill` puts the files into an empty folder and returns those that matter.
    convenience init(_ fill: @Sendable (URL) async throws -> [URL]) async throws {
        let (folder, items) = try await Self.filled(fill)
        self.init(items: items, folder: folder)
    }

    /// The same for work that also has something to tell.
    static func make<Value: Sendable>(
        _ fill: @Sendable (URL) async throws -> (items: [URL], value: Value)
    ) async throws -> (copy: TemporaryCopy, value: Value) {
        let (folder, result) = try await filled(fill)
        return (TemporaryCopy(items: result.items, folder: folder), result.value)
    }

    private init(items: [URL], folder: URL) {
        self.items = items
        self.folder = folder
    }

    deinit {
        TemporaryCopy.remove(folder)
    }

    private static func filled<Value: Sendable>(
        _ fill: @Sendable (URL) async throws -> Value
    ) async throws -> (folder: URL, value: Value) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: attributes)
        do {
            return (folder, try await fill(folder))
        } catch {
            remove(folder)
            throw error
        }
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
