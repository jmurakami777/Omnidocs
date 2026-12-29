import Foundation

/// What the user should know before a very large archive is extracted. While extracting, no file may become
/// larger than the archive says, so these numbers cannot be exceeded.
public enum ArchiveWarning: Equatable, Sendable {
    case manyFiles(Int)
    case large(Int64)
    /// Compressed so strongly that it may be a trap.
    case suspicious(size: Int64, packed: Int64)
}

extension Sequence<ArchiveEntry> {
    public var totalSize: Int64 { reduce(0) { $0.addingWithoutOverflow($1.size) } }
}

extension Int64 {
    /// Sizes come from the archive and can be false, so a sum stops at the largest number.
    func addingWithoutOverflow(_ size: Int64) -> Int64 {
        let (sum, overflow) = addingReportingOverflow(Swift.max(0, size))
        return overflow ? .max : sum
    }
}

public struct ArchiveLimits: Sendable {
    public static let standard = ArchiveLimits()

    /// Beyond this an archive is not even listed.
    public static let maximumEntries = 500_000
    /// Files and folders together. Without a limit, a small archive with very deep paths would fill the memory.
    public static let maximumNodes = 1_000_000

    public let files: Int
    public let size: Int64
    /// Text can shrink to a hundredth. More than that is rare in large files.
    public let ratio: Int64

    public init(files: Int = 20_000, size: Int64 = 4_000_000_000, ratio: Int64 = 200) {
        self.files = files
        self.size = size
        self.ratio = ratio
    }

    /// - Parameter packed: the size of the archive itself, because sizes inside of it can be false.
    public func warning(for entries: [ArchiveEntry], packed: Int64) -> ArchiveWarning? {
        let total = entries.totalSize
        if total > 100_000_000, total / ratio > packed { return .suspicious(size: total, packed: packed) }
        if total > size { return .large(total) }
        return entries.count > files ? .manyFiles(entries.count) : nil
    }
}
