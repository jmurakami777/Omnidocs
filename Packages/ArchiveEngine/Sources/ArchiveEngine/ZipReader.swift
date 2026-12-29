import ArchiveCore
import Dispatch
import Foundation

/// Lists and extracts a ZIP file in place. The table of contents is enough to show it, so opening is quick
/// even when the archive is large.
public actor ZipReader: ArchiveReading {
    #if canImport(Darwin)
    // Reading can block for long, so it gets a thread of its own.
    private let queue = DispatchSerialQueue(label: "com.omnidocs.zip-reader", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    private let url: URL
    private var openHandle: ZipReadHandle?

    public init(url: URL) {
        self.url = url
    }

    /// A ZIP file shows its names without the password.
    public func contents(password: String? = nil, encoding: NameEncoding? = nil) throws -> ArchiveContents {
        let stored = try opened().entries()
        let guess = NameDecoder.guess(for: stored.map { $0.name })
        let used = guess == nil ? nil : encoding ?? guess
        return ArchiveContents(
            entries: stored.map { $0.entry.named(NameDecoder.decode($0.name, as: used)) },
            nameEncoding: used,
            parts: [url]
        )
    }

    public func extract(
        _ entries: [ArchiveEntry], to folder: URL, password: String? = nil, progress: @escaping ArchiveProgress
    ) throws {
        let handle = try opened()
        let writer = ExtractionWriter(folder: folder)
        var bytes = ByteProgress(total: entries.totalSize, report: progress)
        for entry in entries {
            try Task.checkCancellation()
            let path = try EntryPath(entry.path)
            switch entry.kind {
            case .folder:
                try writer.createFolder(path)
            case .link:
                throw ArchiveError.unsafePath(entry.path)
            case .file:
                try writer.writeFile(path, size: entry.size, modified: entry.modified) { write in
                    try handle.read(entry, password: password) { chunk in
                        try write(chunk)
                        bytes.add(chunk.count)
                    }
                }
            }
        }
    }

    private func opened() throws -> ZipReadHandle {
        if let openHandle { return openHandle }
        let handle = try ZipReadHandle(url: url)
        openHandle = handle
        return handle
    }
}
