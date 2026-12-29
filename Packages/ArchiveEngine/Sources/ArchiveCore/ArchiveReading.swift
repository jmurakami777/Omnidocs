import Foundation

public struct ArchiveContents: Equatable, Sendable {
    public let entries: [ArchiveEntry]
    /// How the names were read when the archive does not say it. nil when all of them are certain.
    public let nameEncoding: NameEncoding?
    /// How large the archive itself is, with all its parts.
    public let packedSize: Int64

    /// - Parameter parts: the files that belong to the archive.
    public init(entries: [ArchiveEntry], nameEncoding: NameEncoding?, parts: [URL]) {
        self.entries = entries
        self.nameEncoding = nameEncoding
        packedSize = parts.reduce(0) { sum, part in
            sum + Int64((try? part.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }
}

/// Reports how much is done, from 0 to 1.
public typealias ArchiveProgress = @Sendable (Double) -> Void

/// An archive that is open for reading. Everything in it is untrusted.
public protocol ArchiveReading: Sendable {
    /// - Parameter encoding: for names whose encoding is unknown. nil for the best guess.
    func contents(password: String?, encoding: NameEncoding?) async throws -> ArchiveContents

    /// Writes the entries into `folder`, which must be empty and belong to the caller. When this fails or is
    /// cancelled, only a part of the files is there, and the caller removes the folder.
    /// - Parameter entries: from `contents` of this reader.
    func extract(
        _ entries: [ArchiveEntry], to folder: URL, password: String?, progress: @escaping ArchiveProgress
    ) async throws
}

/// Opens and creates archives. The screens do not know which library does the work.
public protocol ArchiveTools: Sendable {
    /// Looks at the content of the file, not at its name.
    func reader(for archive: URL) async throws -> any ArchiveReading

    /// Creates a ZIP file. With a password every file in it is protected with AES-256.
    func pack(
        _ list: PackingList, into archive: URL, level: CompressionLevel, password: String?,
        progress: @escaping ArchiveProgress
    ) async throws
}

public enum CompressionLevel: Int16, CaseIterable, Sendable {
    case store = 0
    case fast = 2
    case normal = 6
    case smallest = 9
}

/// Turns a number of bytes into a fraction of the whole.
public struct ByteProgress {
    private let total: Int64
    private let report: ArchiveProgress
    private var done: Int64 = 0

    public init(total: Int64, report: @escaping ArchiveProgress) {
        self.total = total
        self.report = report
    }

    public mutating func add(_ count: Int) {
        done += Int64(count)
        report(total > 0 ? min(1, Double(done) / Double(total)) : 1)
    }
}
