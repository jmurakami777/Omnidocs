import CQpdf
import Dispatch
import Foundation
import PDFCore

/// What all calls of the C interface have in common.
enum QpdfCall {
    typealias Report = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Bool
    typealias Receiver = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>?, Int) -> Bool

    // MARK: Reading

    /// Also returns the form of the password that fits.
    static func open(_ file: URL, _ password: String?) throws -> (protection: PDFProtection?, password: String) {
        var forms = PDFPassword.forms(of: password)
        let last = forms.removeLast()
        for form in forms {
            do {
                return (try read(file, form), form)
            } catch PDFError.wrongPassword {}
        }
        return (try read(file, last), last)
    }

    /// Nil for a file without protection.
    static func read(_ file: URL, _ password: String) throws -> PDFProtection? {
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

    /// Collects the objects that C++ sends, one after the other.
    static func receive(
        _ password: String, _ work: (Receiver, UnsafeMutableRawPointer) -> QpdfResult
    ) throws -> [Data] {
        let listener = Listener { _ in }
        let result = withExtendedLifetime(listener) {
            work(receiver, Unmanaged.passUnretained(listener).toOpaque())
        }
        try check(result, password)
        return listener.objects
    }

    // MARK: Writing

    /// Nothing half finished stays behind. Returns what C++ has to say about the new file.
    @discardableResult
    static func write(
        _ target: URL, _ password: String, _ progress: @escaping PDFProgress,
        _ work: (Report, Receiver, UnsafeMutableRawPointer) -> QpdfResult
    ) throws -> [Data] {
        try Task.checkCancellation()
        guard !FileManager.default.fileExists(atPath: target.path) else { throw PDFError.cannotWrite }
        let listener = Listener(progress)
        let result = withExtendedLifetime(listener) {
            work({ context, percent in
                guard let context else { return false }
                // SAFETY: it is the listener from above, which lives until the work is over.
                Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue().progress(Double(percent) / 100)
                return !Task.isCancelled
            }, receiver, Unmanaged.passUnretained(listener).toOpaque())
        }
        try prove(target) {
            try check(result, password)
            return true
        }
        return listener.objects
    }

    /// Removes the new file when it is not what it should be.
    static func prove(_ target: URL, else error: PDFError = .notProtected, _ isRight: () throws -> Bool) throws {
        do {
            guard try isRight() else { throw error }
        } catch {
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private static let receiver: Receiver = { context, bytes, count in
        guard let context, let bytes else { return false }
        // SAFETY: it is the listener of the call, which lives until the work is over.
        let listener = Unmanaged<Listener>.fromOpaque(context).takeUnretainedValue()
        listener.objects.append(Data(bytes: bytes, count: count))
        return !Task.isCancelled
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

/// Only the thread of one call uses it.
private final class Listener {
    let progress: PDFProgress
    var objects: [Data] = []

    init(_ progress: @escaping PDFProgress) {
        self.progress = progress
    }
}

/// Large files take long, so every job gets a thread of its own.
actor QpdfWorker {
    #if canImport(Darwin)
    private let queue = DispatchSerialQueue(label: "com.omnidocs.pdf-writer", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
    #endif

    func run<Value: Sendable>(_ work: @Sendable () throws -> Value) throws -> Value {
        try work()
    }
}
