import Foundation

public struct ArchiveContents: Equatable, Sendable {
    public let entries: [ArchiveEntry]
    /// How the names were read when the archive does not say it. nil when all of them are certain.
    public let nameEncoding: NameEncoding?

    public init(entries: [ArchiveEntry], nameEncoding: NameEncoding?) {
        self.entries = entries
        self.nameEncoding = nameEncoding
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
    func extract(
        _ entries: [ArchiveEntry], to folder: URL, password: String?, progress: @escaping ArchiveProgress
    ) async throws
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
