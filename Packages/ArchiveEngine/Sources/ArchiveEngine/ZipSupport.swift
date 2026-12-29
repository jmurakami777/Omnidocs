import ArchiveCore
import CMinizip
import Foundation

enum ZipStatus {
    static func check(_ status: Int32, isProtected: Bool = false) throws {
        switch status {
        case MZ_OK:
            return
        case MZ_PASSWORD_ERROR:
            throw ArchiveError.wrongPassword
        case MZ_SUPPORT_ERROR:
            throw ArchiveError.unsupported
        case MZ_OPEN_ERROR:
            throw ArchiveError.cannotOpen
        case MZ_WRITE_ERROR:
            throw ArchiveError.cannotWrite
        default:
            // The quick password check lets a few wrong passwords through. They show up as broken data.
            throw isProtected ? ArchiveError.wrongPassword : ArchiveError.damaged
        }
    }
}

extension ArchivePassword {
    static func withCString<Result>(
        _ password: String?,
        _ body: (UnsafePointer<CChar>?) throws -> Result
    ) rethrows -> Result {
        guard let password else { return try body(nil) }
        return try password.withCString { try body($0) }
    }
}
