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

enum ZipPassword {
    /// Limit of the AES extension in minizip-ng.
    static let maximumLength = 128

    /// Accented and Korean letters can be typed in two binary forms. Other ZIP tools use the composed one.
    static func normalized(_ password: String?) throws -> String? {
        guard let password, !password.isEmpty else { return nil }
        let composed = password.precomposedStringWithCanonicalMapping
        guard composed.utf8.count <= maximumLength else { throw ArchiveError.passwordTooLong }
        return composed
    }

    static func withCString<Result>(
        _ password: String?,
        _ body: (UnsafePointer<CChar>?) throws -> Result
    ) rethrows -> Result {
        guard let password else { return try body(nil) }
        return try password.withCString { try body($0) }
    }
}
