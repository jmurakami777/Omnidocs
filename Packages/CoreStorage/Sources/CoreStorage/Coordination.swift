import Foundation
import StorageCore

/// Takes turns with iCloud Drive and other apps that work on the same files.
enum Coordination {
    #if canImport(Darwin)
    /// Waits until the file is complete on the device.
    static func reading<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value {
        try run { coordinator, error, result in
            coordinator.coordinate(readingItemAt: file, error: error) { url in
                result = Result { try work(url) }
            }
        }
    }

    static func moving(_ file: URL, _ work: (URL) throws -> URL) throws -> URL {
        try run { coordinator, error, result in
            coordinator.coordinate(writingItemAt: file, options: .forMoving, error: error) { url in
                result = Result {
                    let target = try work(url)
                    coordinator.item(at: url, didMoveTo: target)
                    return target
                }
            }
        }
    }

    static func replacing<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value {
        try run { coordinator, error, result in
            coordinator.coordinate(writingItemAt: file, options: .forReplacing, error: error) { url in
                result = Result { try work(url) }
            }
        }
    }

    static func deleting<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value {
        try run { coordinator, error, result in
            coordinator.coordinate(writingItemAt: file, options: .forDeleting, error: error) { url in
                result = Result { try work(url) }
            }
        }
    }

    /// For putting something new into a folder.
    static func adding<Value>(to folder: URL, _ work: (URL) throws -> Value) throws -> Value {
        try run { coordinator, error, result in
            coordinator.coordinate(writingItemAt: folder, options: .forMerging, error: error) { url in
                result = Result { try work(url) }
            }
        }
    }

    private static func run<Value>(
        _ start: (NSFileCoordinator, NSErrorPointer, inout Result<Value, any Error>?) -> Void
    ) throws -> Value {
        var error: NSError?
        var result: Result<Value, any Error>?
        start(NSFileCoordinator(), &error, &result)
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
    #else
    static func reading<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value { try work(file) }
    static func moving(_ file: URL, _ work: (URL) throws -> URL) throws -> URL { try work(file) }
    static func replacing<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value { try work(file) }
    static func deleting<Value>(_ file: URL, _ work: (URL) throws -> Value) throws -> Value { try work(file) }
    static func adding<Value>(to folder: URL, _ work: (URL) throws -> Value) throws -> Value { try work(folder) }
    #endif

    /// Waits until a file, or everything in a folder, is on the device. Reading a folder alone would
    /// only bring the list of its files.
    static func download(_ item: URL) throws {
        _ = try reading(item) { $0 }
        guard FileOperations.isFolder(item) else { return }
        for (path, entry) in try FolderListing.scan(item).files where !entry.isFolder {
            try Task.checkCancellation()
            let file = path.url(in: item)
            if !entry.isDownloaded || !isDownloaded(file) { _ = try reading(file) { $0 } }
        }
    }

    /// False for a file that iCloud Drive lists but has not downloaded yet.
    static func isDownloaded(_ file: URL) -> Bool {
        #if canImport(Darwin)
        let values = try? file.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        return values?.ubiquitousItemDownloadingStatus != .notDownloaded
        #else
        return true
        #endif
    }
}
