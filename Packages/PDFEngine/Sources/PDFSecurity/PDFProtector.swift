import CQpdf
import Dispatch
import Foundation
import PDFCore

public struct PDFProtector: PDFProtecting {
    public init() {}

    public func protection(of file: URL, password: String?) async throws -> PDFProtection? {
        try await Worker().run { try Self.open(file, password).protection }
    }

    public func protect(
        _ file: URL, password: String?, with passwords: PDFPasswords, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await Worker().run {
            let password = try Self.openAsOwner(file, password)
            let opening = passwords.opening ?? "", changing = passwords.changing ?? opening
            try Self.write(target, password, progress) { report, context in
                cqpdf_protect(
                    file.path, password, target.path, opening, changing, passwords.permissions.rawValue,
                    report, context
                )
            }
            try Self.prove(target) { try Self.isProtected(target, with: passwords) }
        }
    }

    public func protect(
        _ file: URL, like original: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await Worker().run {
            let (old, password) = try Self.open(original, password)
            try Self.write(target, password, progress) { report, context in
                cqpdf_protect_like(file.path, original.path, password, target.path, report, context)
            }
            try Self.prove(target) {
                guard let old, let new = try Self.read(target, password) else { return false }
                // Where the format allows it, AES takes the place of the old RC4.
                return new.cipher >= old.cipher && new.permissions == old.permissions && new.isOwner == old.isOwner
            }
        }
    }

    public func unprotect(
        _ file: URL, password: String?, to target: URL, progress: @escaping PDFProgress
    ) async throws {
        try await Worker().run {
            let password = try Self.openAsOwner(file, password)
            try Self.write(target, password, progress) { report, context in
                cqpdf_unprotect(file.path, password, target.path, report, context)
            }
            try Self.prove(target) { try Self.read(target, "") == nil }
        }
    }

    // MARK: Reading

    /// Also returns the form of the password that fits.
    private static func open(
        _ file: URL, _ password: String?
    ) throws -> (protection: PDFProtection?, password: String) {
        var forms = PDFPassword.forms(of: password)
        let last = forms.removeLast()
        for form in forms {
            do {
                return (try read(file, form), form)
            } catch PDFError.wrongPassword {}
        }
        return (try read(file, last), last)
    }

    /// Only the author decides about passwords and rights.
    private static func openAsOwner(_ file: URL, _ password: String?) throws -> String {
        let (protection, password) = try open(file, password)
        guard protection?.isOwner != false else { throw PDFError.ownerPasswordRequired }
        return password
    }

    /// Nil for a file without protection.
    private static func read(_ file: URL, _ password: String) throws -> PDFProtection? {
        var protection = QpdfProtection()
        try check(cqpdf_read(file.path, password, &protection), password)
        let cipher: PDFProtection.Cipher
        switch protection.cipher {
        case .none: return nil
        case .RC4: cipher = .rc4
        case .AES128: cipher = .aes128
        case .AES256: cipher = .aes256
        case .other: cipher = .other
        }
        return PDFProtection(
            cipher: cipher, permissions: PDFPermissions(rawValue: protection.permissions).intersection(.all),
            isOwner: protection.isOwner
        )
    }

    // MARK: Writing

    private typealias Report = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Bool

    /// Nothing half finished stays behind.
    private static func write(
        _ target: URL, _ password: String, _ progress: @escaping PDFProgress,
        _ work: (Report, UnsafeMutableRawPointer) -> QpdfResult
    ) throws {
        try Task.checkCancellation()
        guard !FileManager.default.fileExists(atPath: target.path) else { throw PDFError.cannotWrite }
        let listener = Listener(progress)
        let result = withExtendedLifetime(listener) {
            work({ context, percent in
                guard let context else { return false }
                // SAFETY: it is the listener from above, which lives until the work is over.
                Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue().progress(Double(percent) / 100)
                return !Task.isCancelled
            }, Unmanaged.passUnretained(listener).toOpaque())
        }
        try prove(target) {
            try check(result, password)
            return true
        }
    }

    /// Removes the new file when it is not what it should be.
    private static func prove(_ target: URL, _ isRight: () throws -> Bool) throws {
        do {
            guard try isRight() else { throw PDFError.notProtected }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    /// Encryption is proven, not assumed: the finished file is opened again, also without a password.
    private static func isProtected(_ file: URL, with passwords: PDFPasswords) throws -> Bool {
        let opening = passwords.opening ?? "", changing = passwords.changing ?? opening
        if !opening.isEmpty {
            do {
                _ = try read(file, "")
                return false
            } catch PDFError.passwordRequired {}
        }
        let opened = try read(file, opening), changed = try read(file, changing)
        return opened?.cipher == .aes256 && opened?.permissions == passwords.permissions
            && opened?.isOwner == (opening == changing) && changed?.isOwner == true
    }

    private static func check(_ result: QpdfResult, _ password: String) throws {
        switch result {
        case .success: return
        case .damaged: throw PDFError.damaged
        case .wrongPassword: throw password.isEmpty ? PDFError.passwordRequired : .wrongPassword
        case .unsupported: throw PDFError.unsupported
        case .cannotRead: throw PDFError.cannotOpen
        case .cannotWrite: throw PDFError.cannotWrite
        case .noSpace: throw PDFError.noSpace
        case .tooMuchMemory: throw PDFError.tooMuchMemory
        case .stopped: throw CancellationError()
        }
    }
}

private final class Listener {
    let progress: PDFProgress

    init(_ progress: @escaping PDFProgress) {
        self.progress = progress
    }
}

/// Large files take long, so every job gets a thread of its own.
private actor Worker {
    #if canImport(Darwin)
    private let queue = DispatchSerialQueue(label: "com.omnidocs.pdf-protector", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    func run<Value: Sendable>(_ work: @Sendable () throws -> Value) throws -> Value {
        try work()
    }
}
