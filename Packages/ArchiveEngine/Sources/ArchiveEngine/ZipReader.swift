import ArchiveCore
import Foundation

/// Lists and reads a ZIP file in place, without unpacking it.
public actor ZipReader {
    public static let defaultMemoryLimit = 64 * 1024 * 1024

    private let url: URL
    private var openHandle: ZipReadHandle?

    public init(url: URL) {
        self.url = url
    }

    public func entries() throws -> [ArchiveEntry] {
        try opened().entries()
    }

    /// Reads one entry into memory. Meant for previews, therefore limited in size.
    public func data(
        for entry: ArchiveEntry,
        password: String? = nil,
        limit: Int = ZipReader.defaultMemoryLimit
    ) throws -> Data {
        var data = Data()
        try opened().read(entry, password: password) { chunk in
            // Count what really arrives: the size in the archive can be a lie.
            guard data.count + chunk.count <= limit else { throw ArchiveError.tooLarge }
            data.append(contentsOf: chunk)
        }
        return data
    }

    private func opened() throws -> ZipReadHandle {
        if let openHandle { return openHandle }
        let handle = try ZipReadHandle(url: url)
        openHandle = handle
        return handle
    }
}
