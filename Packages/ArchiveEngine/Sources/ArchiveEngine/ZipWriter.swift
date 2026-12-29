import ArchiveCore
import Dispatch
import Foundation

/// Creates a ZIP file. If adding fails or the writer is dropped before `finish`, the file is removed.
/// With a password every file is protected with AES-256. Names and sizes stay readable, in every ZIP file.
public actor ZipWriter {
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

    private static let chunkSize = 64 * 1024

    private let url: URL
    private let password: String?
    private let level: CompressionLevel
    private var state = State.waiting

    public init(url: URL, password: String? = nil, level: CompressionLevel = .normal) {
        self.url = url
        self.password = password
        self.level = level
    }

    /// Packs files, and folders with everything inside.
    public func add(_ list: PackingList, progress: @escaping ArchiveProgress) throws {
        try adding { handle in
            var bytes = ByteProgress(total: list.size, report: progress)
            for item in list.items {
                if item.isFolder {
                    try handle.addFolder(item.path, modified: item.modified)
                    continue
                }
                try handle.addFile(item.path, size: item.size, modified: item.modified) { write in
                    try PackingList.forEachChunk(of: item.url) { chunk in
                        try write(chunk)
                        bytes.add(chunk.count)
                    }
                }
            }
        }
    }

    public func add(_ data: Data, at path: EntryPath, modified: Date = .now) throws {
        try adding { handle in
            try handle.addFile(path, size: Int64(data.count), modified: modified) { write in
                try data.withUnsafeBytes { bytes in
                    for start in stride(from: 0, to: bytes.count, by: Self.chunkSize) {
                        let end = min(start + Self.chunkSize, bytes.count)
                        try write(UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                    }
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
