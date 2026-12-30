import ArchiveCore
import CUnrar
import Foundation

/// One way through a RAR file, from the front to the back. UnRAR keeps its errors per thread, so everything
/// between `init` and the last call must happen without a pause, as it does in an actor without `await`.
final class RarPass {
    /// What the archive says about one file or folder.
    struct Header: Hashable {
        let name: StoredName
        let kind: RarKind
        /// The path of the file that a copy stands for.
        let original: String
        /// Negative when the archive does not say it.
        let size: Int64
        let modified: Date?
        let isProtected: Bool
    }

    /// From the year 1601, where the clock of Windows starts, to 1970.
    private static let secondsBefore1970: TimeInterval = 11_644_473_600

    private let url: URL
    private let archive: OpaquePointer

    init(url: URL, password: String?, memory: UInt64, listsOnly: Bool) throws {
        let password = Array((ArchivePassword.composed(password) ?? "").utf16)
        let megabytes = UInt32(clamping: max(1, memory >> 20)) // 0 would mean no limit.
        let archive = url.withUnsafeFileSystemRepresentation { path in
            path.flatMap { rar_create($0, password, password.count, megabytes) }
        }
        guard let archive else { throw ArchiveError.cannotOpen }
        self.url = url
        self.archive = archive

        let result = rar_open(archive, listsOnly)
        if result == .cannotRead { throw ArchiveError.cannotOpen }
        try check(result)
    }

    deinit {
        rar_free(archive)
    }

    /// Whether a file can only be read after all files before it.
    var isSolid: Bool { rar_is_solid(archive) }

    /// The files that belong to the archive, as far as the pass has come.
    var parts: [URL] {
        (0..<rar_part_count(archive)).compactMap { rar_part(archive, $0) }
            .map { URL(fileURLWithFileSystemRepresentation: $0, isDirectory: false, relativeTo: nil) }
    }

    /// Nil at the end. Every header must be followed by `skip` or `read`.
    func next() throws -> Header? {
        var entry = RarEntry()
        let result = rar_next(archive, &entry)
        if result == .end { return nil }
        try check(result)

        let name = UnsafeBufferPointer(start: entry.name, count: entry.nameLength)
        let original = UnsafeBufferPointer(start: entry.original, count: entry.originalLength)
        return Header(
            // Windows allows half letters in names. They become a sign for something unreadable.
            name: entry.isNameUTF8
                ? StoredName(bytes: Array(String(decoding: name, as: UTF8.self).utf8), isMarkedUTF8: true)
                : StoredName(bytes: Array(name)),
            kind: entry.kind,
            original: String(decoding: original, as: UTF8.self),
            size: entry.size,
            modified: entry.modified == 0 ? nil
                : Date(timeIntervalSince1970: TimeInterval(entry.modified) / 10_000_000 - Self.secondsBefore1970),
            isProtected: entry.isProtected
        )
    }

    func skip() throws {
        try check(rar_skip(archive))
    }

    /// Unpacks the current file and passes it on in pieces.
    func read(_ consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        try withoutActuallyEscaping(consume) { consume in
            let receiver = Receiver(consume)
            let result = withExtendedLifetime(receiver) {
                rar_read(archive, { context, bytes, count in
                    guard let context else { return false }
                    // SAFETY: the context is the receiver below, which lives until `rar_read` is done.
                    let receiver = Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue()
                    return receiver.take(UnsafeRawBufferPointer(start: bytes, count: count))
                }, Unmanaged.passUnretained(receiver).toOpaque())
            }
            // With a wrong password nonsense can arrive first. Then the password is the real reason.
            if let error = receiver.error, result != .wrongPassword { throw error }
            try check(result)
        }
    }

    private func check(_ result: RarResult) throws {
        switch result {
        case .success: return
        case .notAnArchive: throw ArchiveError.notAnArchive
        case .end, .damaged: throw ArchiveError.damaged
        case .cannotRead: throw ArchiveError.cannotRead(url.lastPathComponent)
        case .missingPart: throw ArchiveError.missingPart(missingPart)
        case .passwordRequired: throw ArchiveError.passwordRequired
        case .wrongPassword: throw ArchiveError.wrongPassword
        case .unsupported: throw ArchiveError.unsupported
        case .tooMuchMemory: throw ArchiveError.tooMuchMemory
        case .stopped: throw CancellationError()
        }
    }

    private var missingPart: String? {
        let path = rar_missing_part(archive).map { String(cString: $0) } ?? ""
        return path.isEmpty ? nil : URL(fileURLWithPath: path).lastPathComponent
    }
}

/// Stands between C, which knows no errors, and Swift.
private final class Receiver {
    private let consume: (UnsafeRawBufferPointer) throws -> Void
    private(set) var error: (any Error)?

    init(_ consume: @escaping (UnsafeRawBufferPointer) throws -> Void) {
        self.consume = consume
    }

    func take(_ chunk: UnsafeRawBufferPointer) -> Bool {
        do {
            try Task.checkCancellation()
            try consume(chunk)
            return true
        } catch {
            self.error = error
            return false
        }
    }
}
