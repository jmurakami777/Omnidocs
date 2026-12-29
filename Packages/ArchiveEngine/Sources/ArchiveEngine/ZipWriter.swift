import ArchiveCore
import Dispatch
import Foundation

/// Creates a ZIP file. If adding fails or the writer is dropped before `finish`, the file is removed.
/// With a password every file is protected with AES-256. Names and sizes stay readable, in every ZIP file.
public actor ZipWriter {
    public enum Level: Int16, CaseIterable, Sendable {
        case store = 0
        case fast = 2
        case normal = 6
        case smallest = 9
    }

    private enum State {
        case waiting
        case open(ZipWriteHandle)
        case finished
    }

    #if canImport(Darwin)
    // Packing can take long, so it gets a thread of its own.
    private let queue = DispatchSerialQueue(label: "com.omnidocs.zip-writer", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    private let url: URL
    private let password: String?
    private let level: Level
    private var state = State.waiting

    public init(url: URL, password: String? = nil, level: Level = .normal) {
        self.url = url
        self.password = password
        self.level = level
    }

    /// Packs files, and folders with everything inside. Returns the names of links, which are left out.
    public func add(_ sources: [URL], progress: @escaping ArchiveProgress) throws -> [String] {
        try adding { handle in
            let scan = try FileScan(sources)
            var bytes = ByteProgress(total: scan.items.reduce(0) { $0 + $1.size }, report: progress)
            for item in scan.items {
                if item.isFolder {
                    try handle.addFolder(item.path, modified: item.modified)
                    continue
                }
                try handle.addFile(item.path, size: item.size, modified: item.modified) { write in
                    try FileScan.forEachChunk(of: item.url) { chunk in
                        try write(chunk)
                        bytes.add(chunk.count)
                    }
                }
            }
            return scan.links
        }
    }

    public func add(_ data: Data, at path: EntryPath, modified: Date = .now) throws {
        try adding { handle in
            try handle.addFile(path, size: Int64(data.count), modified: modified) { write in
                var offset = data.startIndex
                while offset < data.endIndex {
                    let end = min(offset + FileScan.chunkSize, data.endIndex)
                    try data[offset..<end].withUnsafeBytes(write)
                    offset = end
                }
            }
        }
    }

    /// Encryption is proven, not assumed: the finished file is opened again and every entry checked.
    public func finish() throws {
        let handle = try opened()
        state = .finished
        try handle.finish()
        guard handle.isProtected else { return }
        do {
            guard try Self.isProtected(url) else { throw ArchiveError.notProtected }
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    static func isProtected(_ url: URL) throws -> Bool {
        try ZipReadHandle(url: url).entries().allSatisfy {
            $0.entry.kind == .folder || $0.entry.protection == .aes(bits: 256)
        }
    }

    private func adding<Value>(_ work: (ZipWriteHandle) throws -> Value) throws -> Value {
        do {
            return try work(opened())
        } catch {
            state = .finished
            throw error
        }
    }

    private func opened() throws -> ZipWriteHandle {
        switch state {
        case .open(let handle):
            return handle
        case .finished:
            throw ArchiveError.cannotWrite
        case .waiting:
            let handle = try ZipWriteHandle(url: url, password: password, level: level.rawValue)
            state = .open(handle)
            return handle
        }
    }
}
