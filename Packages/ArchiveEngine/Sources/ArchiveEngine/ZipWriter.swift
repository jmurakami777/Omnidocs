import ArchiveCore
import Foundation

/// Creates a ZIP file. If adding fails or the writer is dropped before `finish`, the file is removed. With a password every file is protected with AES-256; names and sizes stay readable.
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

    private let url: URL
    private let password: String?
    private let level: Level
    private var state = State.waiting

    public init(url: URL, password: String? = nil, level: Level = .normal) {
        self.url = url
        self.password = password
        self.level = level
    }

    public func add(_ data: Data, at path: EntryPath, modified: Date = .now) throws {
        do {
            try opened().add(data, at: path, modified: modified)
        } catch {
            state = .finished
            throw error
        }
    }

    public func finish() throws {
        let handle = try opened()
        state = .finished
        try handle.finish()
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
