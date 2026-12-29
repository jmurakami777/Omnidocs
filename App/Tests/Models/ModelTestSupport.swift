import CoreStorage
import Foundation
import StorageCore
import StorageTestSupport

/// A real file storage in a temporary folder.
struct TestLibrary {
    let folder: TemporaryFolder
    let library: Library

    init() async throws {
        folder = try TemporaryFolder()
        library = try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support")
        )
    }

    func file(_ path: String, _ content: String = "") throws {
        try folder.file("Documents/\(path)", content)
    }

    func item(_ string: String) async throws -> FileItem {
        let path = FilePath(.workspace, string: string)
        let items = try await library.items(in: path.parent ?? FilePath())
        guard let item = items.first(where: { $0.path == path }) else { throw StorageError.notFound(string) }
        return item
    }
}

/// Waits for something that happens in the background, but not forever.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
