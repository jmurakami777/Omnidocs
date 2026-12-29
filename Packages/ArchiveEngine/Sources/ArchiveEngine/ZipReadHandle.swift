import ArchiveCore
import CMinizip
import Foundation

/// Owns the C objects for one open ZIP file. Not thread-safe: `ZipReader` keeps it on its own actor.
final class ZipReadHandle {
    private static let chunkSize = 64 * 1024
    private static let encryptedFlag: UInt16 = 1
    private static let utf8Flag: UInt16 = 1 << 11

    private var file: UnsafeMutableRawPointer?
    private var buffer: UnsafeMutableRawPointer?
    private var zip: UnsafeMutableRawPointer?

    init(url: URL) throws {
        file = mz_stream_os_create()
        buffer = mz_stream_buffered_create()
        zip = mz_zip_create()
        guard file != nil, buffer != nil, zip != nil else { throw ArchiveError.cannotOpen }

        mz_stream_set_base(buffer, file)
        let status = url.withUnsafeFileSystemRepresentation { path in
            mz_stream_open(buffer, path, MZ_OPEN_MODE_READ)
        }
        guard status == MZ_OK else { throw ArchiveError.cannotOpen }
        try ZipStatus.check(mz_zip_open(zip, buffer, MZ_OPEN_MODE_READ))
    }

    deinit {
        if zip != nil {
            mz_zip_close(zip)
            mz_zip_delete(&zip)
        }
        if buffer != nil {
            mz_stream_close(buffer)
            mz_stream_delete(&buffer)
        }
        if file != nil { mz_stream_delete(&file) }
    }

    /// The entries, and next to each the name as it is stored. The path of an entry is still empty.
    func entries() throws -> [(name: StoredName, entry: ArchiveEntry)] {
        var entries: [(name: StoredName, entry: ArchiveEntry)] = []
        var status = mz_zip_goto_first_entry(zip)
        while status == MZ_OK {
            try Task.checkCancellation()
            guard entries.count < ArchiveLimits.maximumEntries else { throw ArchiveError.tooManyFiles }
            entries.append(try currentEntry())
            status = mz_zip_goto_next_entry(zip)
        }
        guard status == MZ_END_OF_LIST else { throw ArchiveError.damaged }
        return entries
    }

    func read(_ entry: ArchiveEntry, password: String?, consume: (UnsafeRawBufferPointer) throws -> Void) throws {
        try ZipStatus.check(mz_zip_goto_entry(zip, entry.id))
        let isProtected = entry.protection != .none
        let password = try isProtected ? ArchivePassword.normalized(password) : nil
        if isProtected, password == nil { throw ArchiveError.passwordRequired }

        // minizip derives its keys while opening, so the C string is not needed afterwards.
        let opened = ArchivePassword.withCString(password) { mz_zip_entry_read_open(zip, 0, $0) }
        try ZipStatus.check(opened, isProtected: isProtected)

        var isOpen = true
        defer { if isOpen { mz_zip_entry_close(zip) } }

        var received: Int64 = 0
        var chunk = [UInt8](repeating: 0, count: Self.chunkSize)
        while true {
            try Task.checkCancellation()
            let count = chunk.withUnsafeMutableBytes {
                mz_zip_entry_read(zip, $0.baseAddress, Int32($0.count))
            }
            if count == 0 { break }
            guard count > 0 else {
                try ZipStatus.check(count, isProtected: isProtected)
                break
            }
            received += Int64(count)
            try chunk.withUnsafeBytes { try consume(UnsafeRawBufferPointer(rebasing: $0.prefix(Int(count)))) }
        }

        // Closing compares the checksum, so its result matters. minizip skips that comparison
        // when the stored sizes do not match the content, so the length is checked here.
        isOpen = false
        try ZipStatus.check(mz_zip_entry_close(zip), isProtected: isProtected)
        guard received == entry.size else { throw ArchiveError.damaged }
    }

    private func currentEntry() throws -> (name: StoredName, entry: ArchiveEntry) {
        var pointer: UnsafeMutablePointer<mz_zip_file>?
        try ZipStatus.check(mz_zip_entry_get_info(zip, &pointer))
        guard let info = pointer?.pointee else { throw ArchiveError.damaged }

        let name = StoredName(
            bytes: Self.bytes(info.filename, info.filename_size),
            isMarkedUTF8: info.flag & Self.utf8Flag != 0,
            extraField: Self.bytes(info.extrafield, info.extrafield_size)
        )
        return (name, ArchiveEntry(
            id: mz_zip_get_entry(zip),
            path: "",
            kind: currentKind(),
            size: info.uncompressed_size,
            packedSize: info.compressed_size,
            modified: info.modified_date == 0 ? nil : Date(timeIntervalSince1970: TimeInterval(info.modified_date)),
            protection: Self.protection(of: info)
        ))
    }

    private static func bytes(_ start: UnsafeRawPointer?, _ count: UInt16) -> [UInt8] {
        Array(UnsafeRawBufferPointer(start: start, count: start == nil ? 0 : Int(count)))
    }

    private func currentKind() -> ArchiveEntry.Kind {
        if mz_zip_entry_is_symlink(zip) == MZ_OK { return .link }
        return mz_zip_entry_is_dir(zip) == MZ_OK ? .folder : .file
    }

    private static func protection(of info: mz_zip_file) -> ArchiveEntry.Protection {
        guard info.flag & encryptedFlag != 0 else { return .none }
        guard info.aes_version != 0 else { return .zipCrypto }
        // Strength 1, 2 and 3 stand for 128, 192 and 256 bits.
        return .aes(bits: 64 + 64 * Int(info.aes_strength))
    }
}
