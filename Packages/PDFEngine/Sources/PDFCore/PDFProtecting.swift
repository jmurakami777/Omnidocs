import Foundation

/// Reports how much is done, from 0 to 1.
public typealias PDFProgress = @Sendable (Double) -> Void

/// Passwords of PDF files. `target` must not exist yet, and it is gone again when something fails.
public protocol PDFProtecting: Sendable {
    /// Nil for a file without protection.
    func protection(of file: URL, password: String?) async throws -> PDFProtection?

    /// Writes a copy that is protected with AES-256.
    func protect(
        _ file: URL, password: String?, with passwords: PDFPasswords, to target: URL, progress: @escaping PDFProgress
    ) async throws

    /// Writes a copy with the passwords and rights of `original`, for a file that has lost them while it was
    /// changed. `password` is one that opens the original.
    func protect(
        _ file: URL, like original: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws

    /// The file without protection, in memory only. For readers that do not know every form of a password.
    func unprotected(_ file: URL, password: String?) async throws -> Data

    /// Writes a copy without protection.
    func unprotect(_ file: URL, password: String?, to target: URL, progress: @escaping PDFProgress) async throws
}
