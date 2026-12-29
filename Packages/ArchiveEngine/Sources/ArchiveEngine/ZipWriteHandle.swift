import ArchiveCore
import CMinizip
import Foundation

/// Owns the C objects for one ZIP file that is being written. `ZipWriter` keeps it on its own actor.
final class ZipWriteHandle {
    private static let chunkSize = 64 * 1024
    private static let utf8Flag: UInt16 = 1 << 11
    /// "Made on Unix, ZIP version 5.1", needed for AES.
    private static let madeBy: UInt16 = 3 << 8 | 51
    /// AE-2 stores no checksum of the content. AE-1 does, and that would confirm a correct guess.
    private static let aesVersion: UInt16 = 2
    /// An ordinary file that its owner can change and others can read.
    private static let fileAttributes: UInt32 = 0o100644 << 16

    private let password: String?
    private let level: Int16
    private var unfinishedFile: URL?
    private var file: UnsafeMutableRawPointer?
    private var buffer: UnsafeMutableRawPointer?
    private var zip: UnsafeMutableRawPointer?

    init(url: URL, password: String?, level: Int16) throws {
        self.password = try ZipPassword.normalized(password)
        self.level = level
        file = mz_stream_os_create()
        buffer = mz_stream_buffered_create()
        zip = mz_zip_create()
        guard file != nil, buffer != nil, zip != nil else { throw ArchiveError.cannotWrite }

        mz_stream_set_base(buffer, file)
        let mode = MZ_OPEN_MODE_READ | MZ_OPEN_MODE_WRITE | MZ_OPEN_MODE_CREATE
        let status = url.withUnsafeFileSystemRepresentation { mz_stream_open(buffer, $0, mode) }
        guard status == MZ_OK else { throw ArchiveError.cannotWrite }
        unfinishedFile = url
        guard mz_zip_open(zip, buffer, mode) == MZ_OK else { throw ArchiveError.cannotWrite }
    }

    deinit {
        _ = closeAll()
        // Closing makes even a half-written archive look valid, so it must not stay behind.
        if let unfinishedFile { try? FileManager.default.removeItem(at: unfinishedFile) }
    }

    func add(_ data: Data, at path: EntryPath, modified: Date) throws {
        try open(path, modified: modified)
        var isOpen = true
        defer { if isOpen { mz_zip_entry_close(zip) } }

        var offset = data.startIndex
        while offset < data.endIndex {
            try Task.checkCancellation()
            let end = min(offset + Self.chunkSize, data.endIndex)
            let written = data[offset..<end].withUnsafeBytes {
                mz_zip_entry_write(zip, $0.baseAddress, Int32($0.count))
            }
            guard written == Int32(end - offset) else { throw ArchiveError.cannotWrite }
            offset = end
        }

        isOpen = false
        guard mz_zip_entry_close(zip) == MZ_OK else { throw ArchiveError.cannotWrite }
    }

    /// Writes the table of contents. Without it the file is not a valid archive.
    func finish() throws {
        guard closeAll() else { throw ArchiveError.cannotWrite }
        unfinishedFile = nil
    }

    private func open(_ path: EntryPath, modified: Date) throws {
        var info = mz_zip_file()
        info.version_madeby = Self.madeBy
        info.flag = Self.utf8Flag
        info.compression_method = UInt16(MZ_COMPRESS_METHOD_DEFLATE)
        info.external_fa = Self.fileAttributes
        info.modified_date = time_t(modified.timeIntervalSince1970)
        if password != nil {
            info.aes_version = Self.aesVersion
            info.aes_strength = UInt8(MZ_AES_STRENGTH_256)
        }

        // minizip copies the name while opening the entry.
        let status = path.string.withCString { name in
            info.filename = name
            return ZipPassword.withCString(password) { mz_zip_entry_write_open(zip, &info, level, 0, $0) }
        }
        guard status == MZ_OK else { throw ArchiveError.cannotWrite }
    }

    private func closeAll() -> Bool {
        var succeeded = true
        if zip != nil {
            succeeded = mz_zip_close(zip) == MZ_OK
            mz_zip_delete(&zip)
        }
        if buffer != nil {
            succeeded = mz_stream_close(buffer) == MZ_OK && succeeded
            mz_stream_delete(&buffer)
        }
        if file != nil { mz_stream_delete(&file) }
        return succeeded
    }
}
