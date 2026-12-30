import ArchiveCore
import CMinizip
import Foundation

/// Owns the C objects for one ZIP file that is being written. `ZipWriter` keeps it on its own actor.
final class ZipWriteHandle {
    private static let utf8Flag: UInt16 = 1 << 11
    /// "Made on Unix, ZIP version 5.1", needed for AES.
    private static let madeBy: UInt16 = 3 << 8 | 51
    /// AE-2 stores no checksum of the content. AE-1 does, and that would confirm a correct guess.
    private static let aesVersion: UInt16 = 2
    /// An ordinary file that its owner can change and others can read.
    private static let fileAttributes: UInt32 = 0o100644 << 16
    /// The same for a folder, once for Unix and once for Windows.
    private static let folderAttributes: UInt32 = 0o040755 << 16 | 0x10

    let isProtected: Bool
    private let password: String?
    private let level: Int16
    private var unfinishedFile: URL?
    private var file: UnsafeMutableRawPointer?
    private var buffer: UnsafeMutableRawPointer?
    private var zip: UnsafeMutableRawPointer?

    init(url: URL, password: String?, level: Int16) throws {
        self.password = try ArchivePassword.normalized(password)
        self.level = level
        isProtected = self.password != nil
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

    /// `fill` passes the content on in pieces. The size has to be right, because the format for files over
    /// 4 GB is chosen by it.
    func addFile(
        _ path: EntryPath, size: Int64, modified: Date,
        fill: ((UnsafeRawBufferPointer) throws -> Void) throws -> Void
    ) throws {
        try open(path.string, size: size, attributes: Self.fileAttributes, modified: modified, password: password)
        var isOpen = true
        defer { if isOpen { mz_zip_entry_close(zip) } }

        var written: Int64 = 0
        try fill { chunk in
            try Task.checkCancellation()
            guard mz_zip_entry_write(zip, chunk.baseAddress, Int32(chunk.count)) == Int32(chunk.count) else {
                throw errno == ENOSPC ? ArchiveError.noSpace : ArchiveError.cannotWrite
            }
            written += Int64(chunk.count)
        }
        guard written == size else { throw ArchiveError.cannotRead(path.components[path.components.count - 1]) }

        isOpen = false
        guard mz_zip_entry_close(zip) == MZ_OK else { throw ArchiveError.cannotWrite }
    }

    /// Only an empty folder needs an entry of its own, but the date of the others would be lost without it.
    func addFolder(_ path: EntryPath, modified: Date) throws {
        try open(path.string + "/", size: 0, attributes: Self.folderAttributes, modified: modified, password: nil)
        guard mz_zip_entry_close(zip) == MZ_OK else { throw ArchiveError.cannotWrite }
    }

    /// Writes the table of contents. Without it the file is not a valid archive.
    func finish() throws {
        guard closeAll() else { throw errno == ENOSPC ? ArchiveError.noSpace : ArchiveError.cannotWrite }
        unfinishedFile = nil
    }

    private func open(_ name: String, size: Int64, attributes: UInt32, modified: Date, password: String?) throws {
        let date = time_t(modified.timeIntervalSince1970)
        var info = mz_zip_file()
        info.version_madeby = Self.madeBy
        info.flag = Self.utf8Flag
        info.compression_method = UInt16(MZ_COMPRESS_METHOD_DEFLATE)
        info.external_fa = attributes
        info.uncompressed_size = size
        // The basic format knows only the local time of the person who packs. With all three dates set,
        // minizip adds the exact time in UTC, which is right in every time zone.
        info.modified_date = date
        info.accessed_date = date
        info.creation_date = date
        if password != nil {
            info.aes_version = Self.aesVersion
            info.aes_strength = UInt8(MZ_AES_STRENGTH_256)
        }

        // minizip copies the name while opening the entry.
        let status = name.withCString { name in
            info.filename = name
            return ArchivePassword.withCString(password) { mz_zip_entry_write_open(zip, &info, level, 0, $0) }
        }
        guard status == MZ_OK else { throw errno == ENOSPC ? ArchiveError.noSpace : ArchiveError.cannotWrite }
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
