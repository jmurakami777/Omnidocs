import Foundation
import StorageCore

/// Brings the search index up to date: compares it with the files and reads what is new or has changed.
struct SearchIndexer: Sendable {
    private static let batchSize = 20

    let index: SearchIndex
    let locations: Locations
    private let sources: [String: any TextSource]
    /// Searching goes on while this one is reading.
    private let worker = FileWorker()

    init(index: SearchIndex, locations: Locations, sources: [any TextSource]) {
        self.index = index
        self.locations = locations
        let pairs = sources.flatMap { source in source.fileExtensions.map { ($0, source) } }
        self.sources = Dictionary(pairs) { first, _ in first }
    }

    /// - Parameter folder: nil for everything the user can see.
    /// - Parameter onProgress: called after every few files.
    func update(_ folder: FilePath?, onProgress: () async throws -> Void) async throws {
        try await worker.run {
            for (folder, scan) in try scans(folder) {
                try index.compare(folder, with: scan) { !$0.isFolder && $0.isDownloaded && source(for: $0.name) != nil }
            }
        }
        while true {
            let files = try await worker.run { try index.waiting(in: folder, limit: Self.batchSize) }
            if files.isEmpty { return }
            for file in files {
                try await worker.run {
                    try Task.checkCancellation()
                    try index.store(text(of: file.path), for: file.id)
                }
            }
            try await onProgress()
        }
    }

    private func scans(_ folder: FilePath?) throws -> [(folder: FilePath, scan: Scan)] {
        if let folder { return try [scan(folder)].compactMap { $0 } }
        let places = try locations.places.all()
        try index.keepOnly(Set(places.map(\.path.place)).union([.workspace]))
        return try ([FilePath()] + places.map(\.path)).compactMap(scan)
    }

    /// Nil when the folder is out of reach at the moment, for example on a drive that is not connected.
    private func scan(_ path: FilePath) throws -> (folder: FilePath, scan: Scan)? {
        guard let root = try? locations.url(of: FilePath(path.place)) else { return nil }
        guard let entry = FolderListing.entry(at: path.url(in: root)), !entry.isFolder, let folder = path.parent else {
            return try (path, FolderListing.scan(root, from: path))
        }
        // A single file from outside. iOS shows nothing else of its folder.
        return (folder, Scan(files: [path: entry]))
    }

    private func source(for name: String) -> (any TextSource)? {
        sources[FileName.split(name).fileExtension.lowercased()]
    }

    /// Nil for a file without text, and for one that cannot be read. It is tried again when it has changed.
    private func text(of path: FilePath) -> FileText? {
        guard let source = source(for: path.name), let url = try? locations.url(of: path),
              // Reading would start a download.
              FolderListing.entry(at: url)?.isDownloaded == true
        else { return nil }
        return try? source.text(of: url)
    }
}
