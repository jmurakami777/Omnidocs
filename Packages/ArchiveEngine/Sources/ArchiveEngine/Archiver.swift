import ArchiveCore
import Foundation

/// All archive types of the app behind one door.
public struct Archiver: ArchiveTools {
    public init() {}

    public func reader(for archive: URL) async throws -> any ArchiveReading {
        switch try ArchiveFormat(of: archive) {
        case .zip: ZipReader(url: archive)
        case .rar: throw ArchiveError.unsupported
        }
    }

    public func pack(
        _ list: PackingList, into archive: URL, level: CompressionLevel, password: String?,
        progress: @escaping ArchiveProgress
    ) async throws {
        let writer = ZipWriter(url: archive, password: password, level: level)
        try await writer.add(list, progress: progress)
        try await writer.finish()
    }
}
