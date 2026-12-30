import StorageCore
import UniformTypeIdentifiers
import UIKit

/// Drag and drop: files as such for other apps, only their path for moves inside OmniDocs.
enum FileDrag {
    /// Declared in project.yml. Other apps never see it.
    static let pathType = UTType(exportedAs: "com.omnidocs.file-path")
    static let acceptedTypes = [pathType, .item]

    static func provider(for item: FileItem, library: any FileLibrary) -> NSItemProvider {
        let path = item.path
        let provider = NSItemProvider()
        provider.suggestedName = item.name
        provider.registerDataRepresentation(forTypeIdentifier: pathType.identifier, visibility: .ownProcess) { finish in
            finish(try? JSONEncoder().encode(path), nil)
            return nil
        }
        let type = item.isFolder ? UTType.folder : UTType(filenameExtension: item.typeName) ?? .data
        provider.registerFileRepresentation(forTypeIdentifier: type.identifier, visibility: .all) { finish in
            let answer = Answer(finish: finish)
            Task {
                do {
                    answer.finish(try await library.url(for: path), false, nil)
                } catch {
                    answer.finish(nil, false, error)
                }
            }
            return nil
        }
        return provider
    }

    // SAFETY: iOS expects this answer later and from any thread. It is given exactly once.
    private struct Answer: @unchecked Sendable {
        let finish: (URL?, Bool, (any Error)?) -> Void
    }

    /// The path of a file that comes from OmniDocs itself.
    @MainActor
    static func path(in provider: NSItemProvider) async -> FilePath? {
        guard provider.hasItemConformingToTypeIdentifier(pathType.identifier) else { return nil }
        let data = await withCheckedContinuation { continuation in
            _ = provider.loadDataRepresentation(forTypeIdentifier: pathType.identifier) { data, _ in
                continuation.resume(returning: data)
            }
        }
        return data.flatMap { try? JSONDecoder().decode(FilePath.self, from: $0) }
    }

    /// A copy of a file that another app offers.
    @MainActor
    static func file(in provider: NSItemProvider) async throws -> URL {
        let type = provider.registeredTypeIdentifiers.first ?? UTType.item.identifier
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                continuation.resume(with: Result {
                    guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                    return try keep(url)
                })
            }
        }
    }

    /// iOS deletes the offered file at once, so it is copied before that.
    private static func keep(_ file: URL) throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appending(path: file.lastPathComponent)
        try FileManager.default.copyItem(at: file, to: copy)
        return copy
    }

    /// Each copy has a folder of its own.
    static func removeCopies(_ copies: [URL]) {
        Task.detached(priority: .utility) {
            for copy in copies { try? FileManager.default.removeItem(at: copy.deletingLastPathComponent()) }
        }
    }
}
