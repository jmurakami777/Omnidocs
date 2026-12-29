import ArchiveCore
import Foundation
import UnrarKit

/// Lists and reads a RAR file. For an archive in several parts, open the first one.
public actor RarReader {
    private let url: URL
    private let password: String?
    private var openArchive: URKArchive?

    public init(url: URL, password: String? = nil) {
        self.url = url
        self.password = password
    }

    public func entries() throws -> [ArchiveEntry] {
        try translatingErrors {
            try files().enumerated().map { index, info in
                ArchiveEntry(
                    id: Int64(index),
                    path: info.filename,
                    kind: info.isDirectory ? .folder : .file,
                    size: info.uncompressedSize,
                    packedSize: info.compressedSize,
                    modified: info.timestamp,
                    protection: info.isEncryptedWithPassword ? .rar : .none
                )
            }
        }
    }

    public func data(for entry: ArchiveEntry) throws -> Data {
        try translatingErrors(isProtected: entry.protection != .none) {
            // Listing first walks through all parts. UnrarKit never returns from extracting
            // when a part is missing, while listing reports it.
            let listed = try files()
            guard let index = Int(exactly: entry.id), listed.indices.contains(index),
                  listed[index].filename == entry.path
            else { throw ArchiveError.cannotOpen }
            return try opened().extractData(listed[index])
        }
    }

    /// The files that belong to this archive, in order.
    public func volumes() throws -> [URL] {
        try translatingErrors { try opened().listVolumeURLs() }
    }

    /// A file that continues in the next part is reported once per part, so names are counted once.
    private func files() throws -> [URKFileInfo] {
        var names = Set<String>()
        var files: [URKFileInfo] = []
        try opened().iterateFileInfo { info, _ in
            if names.insert(info.filename).inserted { files.append(info) }
        }
        return files
    }

    private func opened() throws -> URKArchive {
        if let openArchive { return openArchive }
        let archive = try URKArchive(url: url)
        archive.password = password
        openArchive = archive
        return archive
    }

    private func translatingErrors<Result>(isProtected: Bool = false, _ body: () throws -> Result) throws -> Result {
        do {
            return try body()
        } catch {
            throw Self.translate(error as NSError, isProtected: isProtected)
        }
    }

    private static func translate(_ error: NSError, isProtected: Bool) -> any Error {
        guard error.domain == "URKErrorDomain" else { return ArchiveError.cannotOpen }
        return switch URKErrorCode(rawValue: error.code) {
        case .missingPassword: ArchiveError.passwordRequired
        case .badPassword: ArchiveError.wrongPassword
        // Older RAR files have no password check, so a wrong password looks like broken data.
        case .badData: isProtected ? ArchiveError.wrongPassword : ArchiveError.damaged
        // The first file was found, so this is about one of the next parts.
        case .open: ArchiveError.damaged
        case .archiveNotFound, .badArchive, .unknownFormat: ArchiveError.cannotOpen
        case .largeDictionary: ArchiveError.unsupported
        case .userCancelled: CancellationError()
        default: ArchiveError.damaged
        }
    }
}
