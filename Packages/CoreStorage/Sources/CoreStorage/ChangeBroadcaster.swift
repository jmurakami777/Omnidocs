import Foundation
import Synchronization

/// Tells every open window that files, tags or places may have changed.
final class ChangeBroadcaster: Sendable {
    private let listeners = Mutex<[UUID: AsyncStream<Void>.Continuation]>([:])

    var hasListeners: Bool { listeners.withLock { !$0.isEmpty } }

    func send() {
        for listener in listeners.withLock({ Array($0.values) }) {
            listener.yield()
        }
    }

    /// For work that can fail before it listens.
    func whileListening(_ work: (AsyncStream<Void>) async throws -> Void) async throws {
        let id = UUID()
        let stream = stream(watching: nil, id: id)
        defer { listeners.withLock { $0[id] }?.finish() }
        try await work(stream)
    }

    /// With `folder`, also reports what other apps add, rename or remove directly inside it.
    func stream(watching folder: URL?, id: UUID = UUID()) -> AsyncStream<Void> {
        // Several changes in a row are one reason to reload, not many.
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        #if canImport(Darwin)
        let watcher = folder.flatMap { FolderWatcher($0) { continuation.yield() } }
        #endif
        continuation.onTermination = { [weak self] _ in
            #if canImport(Darwin)
            watcher?.stop()
            #endif
            self?.listeners.withLock { $0[id] = nil }
        }
        listeners.withLock { $0[id] = continuation }
        return stream
    }
}

#if canImport(Darwin)
// SAFETY: `source` never changes after creation, and dispatch sources may be used from any thread.
private final class FolderWatcher: @unchecked Sendable {
    private let source: any DispatchSourceFileSystemObject

    init?(_ folder: URL, onChange: @escaping @Sendable () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: [.write, .rename, .delete], queue: .global(qos: .utility)
        )
        source.setEventHandler { onChange() }
        source.setCancelHandler { close(descriptor) }
        source.activate()
    }

    func stop() {
        source.cancel()
    }
}
#endif
