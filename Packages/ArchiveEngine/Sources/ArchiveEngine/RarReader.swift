import ArchiveCore
import Dispatch
import Foundation

/// Lists and extracts a RAR archive in place, also one in several parts. Any part can be opened.
///
/// A RAR archive has no table of contents. Listing goes through all parts, but does not unpack anything.
public actor RarReader: ArchiveReading {
    /// What extracting needs to know. Everything goes by the position in the archive.
    private struct Index {
        var entries: [ArchiveEntry] = []
        /// To notice when the archive is no longer the one that was listed.
        var headers: [Int] = []
        /// Where the content of a copy lies.
        var sources: [Int: Int] = [:]
        /// Files that are listed, but cannot be extracted.
        var problems: [Int: ArchiveError] = [:]
    }

    private struct Target {
        let path: EntryPath
        let entry: ArchiveEntry
    }

    #if canImport(Darwin)
    // Reading can block for long, so it gets a thread of its own.
    private let queue = DispatchSerialQueue(label: "com.omnidocs.rar-reader", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    private let url: URL
    private let memory: UInt64
    private var index = Index()

    /// - Parameter memory: how many bytes unpacking a file may take. The archive says how much it needs, and
    ///   iOS ends an app that takes too much.
    public init(url: URL, memory: UInt64 = ProcessInfo.processInfo.physicalMemory / 4) {
        self.url = url
        self.memory = memory
    }

    // MARK: Listing

    public func contents(password: String? = nil, encoding: NameEncoding? = nil) throws -> ArchiveContents {
        let pass = try RarPass(url: url, password: password, memory: memory, listsOnly: true)
        var headers: [RarPass.Header] = []
        while let header = try pass.next() {
            try Task.checkCancellation()
            guard headers.count < ArchiveLimits.maximumEntries else { throw ArchiveError.tooManyFiles }
            headers.append(header)
            try pass.skip()
        }
        let guess = NameDecoder.guess(for: headers.map(\.name))
        let used = guess == nil ? nil : encoding ?? guess
        index = Self.index(headers, encoding: used)
        return ArchiveContents(entries: index.entries, nameEncoding: used, parts: pass.parts)
    }

    private static func index(_ headers: [RarPass.Header], encoding: NameEncoding?) -> Index {
        var index = Index()
        // Where the content of each file lies, by its path. Copies refer to an earlier file.
        var places: [String: Int] = [:]
        for (position, header) in headers.enumerated() {
            let path = NameDecoder.decode(header.name, as: encoding)
            var size = header.kind == .file ? header.size : 0, isProtected = header.isProtected
            if header.kind == .copy {
                if let source = places[header.original] {
                    index.sources[position] = source
                    size = index.entries[source].size
                    isProtected = index.entries[source].protection != .none
                } else {
                    index.problems[position] = .damaged
                }
            } else if size < 0 {
                index.problems[position] = .unsupported
                size = 0
            }
            if header.kind == .file || header.kind == .copy, index.problems[position] == nil {
                places[path] = index.sources[position] ?? position
            }
            index.headers.append(header.hashValue)
            index.entries.append(ArchiveEntry(
                id: Int64(position), path: path, kind: kind(of: header), size: size, modified: header.modified,
                protection: isProtected ? .rar : .none
            ))
        }
        return index
    }

    private static func kind(of header: RarPass.Header) -> ArchiveEntry.Kind {
        switch header.kind {
        case .file, .copy: .file
        case .folder: .folder
        case .link: .link
        }
    }

    // MARK: Extracting

    public func extract(
        _ entries: [ArchiveEntry], to folder: URL, password: String? = nil, progress: @escaping ArchiveProgress
    ) throws {
        let writer = ExtractionWriter(folder: folder)
        let targets = try prepare(entries, with: writer)
        guard let last = targets.keys.max() else { return }
        guard index.entries.indices.contains(last) else { throw ArchiveError.damaged }

        let pass = try RarPass(url: url, password: password, memory: memory, listsOnly: false)
        var bytes = ByteProgress(total: work(for: targets, isSolid: pass.isSolid), report: progress)
        for position in 0...last {
            try Task.checkCancellation()
            guard try pass.next()?.hashValue == index.headers[position] else { throw ArchiveError.damaged }
            if let targets = targets[position] {
                try Self.write(targets, from: pass, with: writer, bytes: &bytes)
            } else if pass.isSolid {
                // Skipping would unpack it as well, but could not be stopped.
                try pass.read { bytes.add($0.count) }
            } else {
                try pass.skip()
            }
        }
    }

    /// Creates the folders and finds out where the content of each file lies.
    private func prepare(_ entries: [ArchiveEntry], with writer: ExtractionWriter) throws -> [Int: [Target]] {
        var targets: [Int: [Target]] = [:]
        for entry in entries {
            let path = try EntryPath(entry.path), position = Int(entry.id)
            switch entry.kind {
            case .folder:
                try writer.createFolder(path)
            case .link:
                throw ArchiveError.unsafePath(entry.path)
            case .file:
                if let problem = index.problems[position] { throw problem }
                targets[index.sources[position] ?? position, default: []].append(Target(path: path, entry: entry))
            }
        }
        return targets
    }

    /// How many bytes pass by until the last file is there.
    private func work(for targets: [Int: [Target]], isSolid: Bool) -> Int64 {
        guard isSolid, let last = targets.keys.max() else { return targets.values.joined().map(\.entry).totalSize }
        let unpacked = (0...last).filter { index.sources[$0] == nil }.map { index.entries[$0] }
        let copied = targets.values.flatMap { $0.dropFirst() }.map(\.entry)
        return (unpacked + copied).totalSize
    }

    /// The first file comes from the archive, the others with the same content from the first.
    private static func write(
        _ targets: [Target], from pass: RarPass, with writer: ExtractionWriter, bytes: inout ByteProgress
    ) throws {
        var source: URL?
        for target in targets {
            let entry = target.entry
            let file = try writer.writeFile(target.path, size: entry.size, modified: entry.modified) { write in
                try read(source, or: pass) { chunk in
                    try write(chunk)
                    bytes.add(chunk.count)
                }
            }
            source = source ?? file
        }
    }

    private static func read(
        _ file: URL?, or pass: RarPass, _ consume: (UnsafeRawBufferPointer) throws -> Void
    ) throws {
        guard let file else { return try pass.read(consume) }
        try PackingList.forEachChunk(of: file) { chunk in
            try Task.checkCancellation()
            try consume(chunk)
        }
    }
}
