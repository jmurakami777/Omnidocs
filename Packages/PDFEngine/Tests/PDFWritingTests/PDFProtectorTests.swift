import Foundation
import PDFCore
@testable import PDFWriting
import Testing

struct PDFProtectorTests {
    /// A file that was made after the PDF standard, without qpdf. See `Samples/README.md`.
    struct Foreign: Sendable, CustomTestStringConvertible {
        let name: String
        let user: String?
        let owner: String
        let cipher: PDFProtection.Cipher
        let permissions: PDFPermissions

        var testDescription: String { name }

        func url() throws -> URL {
            try #require(Bundle.module.url(forResource: name, withExtension: "pdf", subdirectory: "Samples"))
        }
    }

    static let foreign = [
        Foreign(name: "rc4-40", user: "user", owner: "owner", cipher: .rc4, permissions: .all),
        // In a file of this age the password is not in Unicode.
        Foreign(name: "rc4-128", user: "müdir", owner: "owner", cipher: .rc4, permissions: .printing),
        Foreign(
            name: "aes-128", user: "user", owner: "owner", cipher: .aes128,
            permissions: [.printing, .printingInHighQuality, .fillingForms]
        ),
        Foreign(
            name: "rc4-filter", user: nil, owner: "owner", cipher: .rc4,
            permissions: [.printing, .printingInHighQuality]
        ),
        Foreign(name: "aes-256", user: "пароль", owner: "비밀번호", cipher: .aes256, permissions: [.printing, .copying]),
    ]

    let folder: SampleFolder
    let plain: URL
    let target: URL
    let protector = PDFProtector()

    init() throws {
        folder = try SampleFolder()
        plain = try folder.write(SamplePDF.data)
        target = folder.url.appendingPathComponent("target.pdf")
    }

    // MARK: Protecting

    @Test func protectsPDFWithAES256() async throws {
        let passwords = try PDFPasswords(opening: "Açar 열쇠", changing: "ключ", permissions: [.printing, .copying])
        #expect(try await protector.protection(of: plain, password: nil) == nil)
        try await protector.protect(plain, password: nil, with: passwords, to: target) { _ in }

        await #expect(throws: PDFError.passwordRequired) { try await protector.protection(of: target, password: nil) }
        await #expect(throws: PDFError.wrongPassword) { try await protector.protection(of: target, password: "a") }
        let opened = try await protector.protection(of: target, password: "Açar 열쇠")
        #expect(opened == PDFProtection(cipher: .aes256, permissions: [.printing, .copying], isOwner: false))
        #expect(try await protector.protection(of: target, password: "ключ")?.isOwner == true)

        #expect(try Data(contentsOf: target).range(of: Data(SamplePDF.text.utf8)) == nil)
        #expect(try Data(contentsOf: plain) == SamplePDF.data)
    }

    @Test func onePasswordIsEnough() async throws {
        try await protector.protect(plain, password: nil, with: PDFPasswords(opening: "a"), to: target) { _ in }
        let protection = try await protector.protection(of: target, password: "a")
        #expect(protection == PDFProtection(cipher: .aes256, permissions: .all, isOwner: true))
    }

    /// Apple's apps know the password only with its letters taken apart, so the file has it in both forms.
    @Test func oneFileOpensInAllApps() async throws {
        let password = "A\u{E7}ar \u{D55C}"
        try await protector.protect(plain, password: nil, with: PDFPasswords(opening: password), to: target) { _ in }
        #expect(try QpdfCall.read(target, password)?.isOwner == false)
        #expect(try QpdfCall.read(target, PDFPassword.apart(password))?.isOwner == true)
        // Whoever knows it may do everything, in whatever form it is typed.
        for form in [password, PDFPassword.apart(password)] {
            #expect(try await protector.protection(of: target, password: form)?.isOwner == true)
        }
    }

    @Test func readsAProtectedFileIntoTheMemory() async throws {
        try await protector.protect(plain, password: nil, with: PDFPasswords(opening: "a"), to: target) { _ in }
        let copy = try await protector.unprotected(target, password: "a")
        #expect(copy.range(of: Data(SamplePDF.text.utf8)) != nil && copy.range(of: Data("/Encrypt".utf8)) == nil)
        await #expect(throws: PDFError.wrongPassword) { try await protector.unprotected(target, password: "b") }
        await #expect(throws: PDFError.passwordRequired) { try await protector.unprotected(target, password: nil) }
    }

    @Test func limitsAFileThatEveryoneCanOpen() async throws {
        let passwords = try PDFPasswords(opening: nil, changing: "a", permissions: .printing)
        try await protector.protect(plain, password: nil, with: passwords, to: target) { _ in }
        let protection = try await protector.protection(of: target, password: nil)
        #expect(protection == PDFProtection(cipher: .aes256, permissions: .printing, isOwner: false))
    }

    /// Accents and Korean letters can be typed in two binary forms.
    @Test func theFormOfThePasswordDoesNotMatter() async throws {
        let password = "geñeş 회의"
        let forms = [password.decomposedStringWithCanonicalMapping, password.precomposedStringWithCanonicalMapping]
        try await protector.protect(plain, password: nil, with: PDFPasswords(opening: forms[0]), to: target) { _ in }
        for form in forms { #expect(try await protector.protection(of: target, password: form) != nil) }
    }

    // MARK: Files from other apps

    @Test(arguments: foreign)
    func readsFilesOfOtherApps(_ file: Foreign) async throws {
        let url = try file.url()
        let opened = try await protector.protection(of: url, password: file.user)
        #expect(opened == PDFProtection(cipher: file.cipher, permissions: file.permissions, isOwner: false))
        #expect(try await protector.protection(of: url, password: file.owner)?.isOwner == true)
        await #expect(throws: PDFError.wrongPassword) { try await protector.protection(of: url, password: "wrong") }
    }

    /// After a change the file has the same two passwords, although the user knows only one of them.
    @Test(arguments: foreign)
    func keepsTheProtectionOfAChangedFile(_ file: Foreign) async throws {
        try await protector.protect(plain, like: file.url(), password: file.user, to: target) { _ in }
        let opened = try #require(try await protector.protection(of: target, password: file.user))
        #expect(opened.cipher >= file.cipher)
        #expect(opened.permissions == file.permissions)
        #expect(!opened.isOwner)
        #expect(try await protector.protection(of: target, password: file.owner)?.isOwner == true)

        // The content is that of the changed file.
        let open = folder.url.appendingPathComponent("open.pdf")
        try await protector.unprotect(target, password: file.owner, to: open) { _ in }
        #expect(try Data(contentsOf: open).range(of: Data(SamplePDF.text.utf8)) != nil)
        #expect(try await protector.protection(of: open, password: nil) == nil)
    }

    @Test func aFileWithoutProtectionIsNoModel() async throws {
        await #expect(throws: PDFError.notProtected) {
            try await protector.protect(plain, like: plain, password: nil, to: target) { _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func onlyTheAuthorChangesThePasswords() async throws {
        let file = try #require(Self.foreign.last)
        await #expect(throws: PDFError.ownerPasswordRequired) {
            try await protector.unprotect(file.url(), password: file.user, to: target) { _ in }
        }
        await #expect(throws: PDFError.ownerPasswordRequired) {
            let passwords = try PDFPasswords(opening: "a")
            try await protector.protect(file.url(), password: file.user, with: passwords, to: target) { _ in }
        }
        #expect(!FileManager.default.fileExists(atPath: target.path))
        try await protector.protect(
            file.url(), password: file.owner, with: PDFPasswords(opening: "a"), to: target
        ) { _ in }
        #expect(try await protector.protection(of: target, password: "a")?.isOwner == true)
    }

    @Test func doesNotOpenFilesForCertificates() async throws {
        let url = try #require(
            Bundle.module.url(forResource: "certificate", withExtension: "pdf", subdirectory: "Samples")
        )
        await #expect(throws: PDFError.unsupported) { try await protector.protection(of: url, password: nil) }
    }

    // MARK: Failing

    @Test func leavesNothingBehindWhenItIsStopped() async throws {
        let (protector, plain, target) = (protector, plain, target)
        let task = Task {
            try await protector.protect(plain, password: nil, with: PDFPasswords(opening: "a"), to: target) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func neverOverwritesAFile() async throws {
        let old = try folder.write(Data("old".utf8), to: "old.pdf")
        await #expect(throws: PDFError.cannotWrite) {
            try await protector.protect(plain, password: nil, with: PDFPasswords(opening: "a"), to: old) { _ in }
        }
        #expect(try Data(contentsOf: old) == Data("old".utf8))
    }

    @Test func explainsWhatCannotBeOpened() async throws {
        let text = try folder.write(Data("Bu PDF däl".utf8), to: "text.pdf")
        await #expect(throws: PDFError.damaged) { try await protector.protection(of: text, password: nil) }
        await #expect(throws: PDFError.cannotOpen) { try await protector.protection(of: target, password: nil) }
        let nowhere = folder.url.appendingPathComponent("missing/target.pdf")
        await #expect(throws: PDFError.cannotWrite) {
            try await protector.protect(plain, password: nil, with: PDFPasswords(opening: "a"), to: nowhere) { _ in }
        }
    }

    /// Whatever is in a file, the app must survive it.
    @Test func survivesDamagedFiles() async throws {
        var random = Repeatable()
        for file in Self.foreign {
            let data = try Data(contentsOf: file.url())
            for _ in 0..<60 {
                var damaged = data
                for _ in 0..<Int.random(in: 1...8, using: &random) {
                    damaged[Int.random(in: 0..<damaged.count, using: &random)] = .random(in: 0...255, using: &random)
                }
                if Bool.random(using: &random) { damaged.removeLast(Int.random(in: 1..<damaged.count, using: &random)) }
                let url = try folder.write(damaged, to: "damaged.pdf")
                try? FileManager.default.removeItem(at: target)
                _ = try? await protector.protection(of: url, password: file.owner)
                _ = try? await protector.unprotect(url, password: file.owner, to: target) { _ in }
                _ = try? await protector.protect(plain, like: url, password: file.owner, to: target) { _ in }
            }
        }
    }

    /// The build job opens this file with other tools, so the proof does not rest on qpdf alone.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SAMPLE_DIR"] != nil))
    func writesASampleForOtherTools() async throws {
        let directory = try URL(fileURLWithPath: #require(ProcessInfo.processInfo.environment["SAMPLE_DIR"]))
        let file = directory.appendingPathComponent("aes256.pdf")
        try? FileManager.default.removeItem(at: file)
        let passwords = try PDFPasswords(opening: "Açar 열쇠", changing: "ключ", permissions: .printing)
        try await protector.protect(plain, password: nil, with: passwords, to: file) { _ in }
    }
}
