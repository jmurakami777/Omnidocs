import CQpdf
import Foundation
import PDFCore

public struct PDFProtector: PDFProtecting {
    public init() {}

    public func protection(of file: URL, password: String?) async throws -> PDFProtection? {
        try await QpdfWorker().run { try QpdfCall.open(file, password).protection }
    }

    public func protect(
        _ file: URL, password: String?, with passwords: PDFPasswords, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await QpdfWorker().run {
            let password = try Self.openAsOwner(file, password)
            let opening = passwords.opening ?? "", changing = passwords.changing ?? opening
            try QpdfCall.write(target, password, progress) { report, _, context in
                cqpdf_protect(
                    file.path, password, target.path, opening, changing, passwords.permissions.rawValue,
                    report, context
                )
            }
            try QpdfCall.prove(target) { try Self.isProtected(target, with: passwords) }
        }
    }

    public func protect(
        _ file: URL, like original: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await QpdfWorker().run {
            let (old, password) = try QpdfCall.open(original, password)
            try QpdfCall.write(target, password, progress) { report, _, context in
                cqpdf_protect_like(file.path, original.path, password, target.path, report, context)
            }
            try QpdfCall.prove(target) {
                guard let old, let new = try QpdfCall.read(target, password) else { return false }
                return new.isAtLeast(old)
            }
        }
    }

    public func unprotect(
        _ file: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await QpdfWorker().run {
            let password = try Self.openAsOwner(file, password)
            try QpdfCall.write(target, password, progress) { report, _, context in
                cqpdf_unprotect(file.path, password, target.path, report, context)
            }
            try QpdfCall.prove(target) { try QpdfCall.read(target, "") == nil }
        }
    }

    /// Only the author decides about passwords and rights.
    private static func openAsOwner(_ file: URL, _ password: String?) throws -> String {
        let (protection, password) = try QpdfCall.open(file, password)
        guard protection?.isOwner != false else { throw PDFError.ownerPasswordRequired }
        return password
    }

    /// Encryption is proven, not assumed: the finished file is opened again, also without a password.
    private static func isProtected(_ file: URL, with passwords: PDFPasswords) throws -> Bool {
        let opening = passwords.opening ?? "", changing = passwords.changing ?? opening
        if !opening.isEmpty {
            do {
                _ = try QpdfCall.read(file, "")
                return false
            } catch PDFError.passwordRequired {}
        }
        let opened = try QpdfCall.read(file, opening), changed = try QpdfCall.read(file, changing)
        return opened?.cipher == .aes256 && opened?.permissions == passwords.permissions
            && opened?.isOwner == (opening == changing) && changed?.isOwner == true
    }
}

extension PDFProtection {
    /// Where the format allows it, AES takes the place of the old RC4.
    func isAtLeast(_ old: PDFProtection) -> Bool {
        cipher >= old.cipher && permissions == old.permissions && isOwner == old.isOwner
    }
}
