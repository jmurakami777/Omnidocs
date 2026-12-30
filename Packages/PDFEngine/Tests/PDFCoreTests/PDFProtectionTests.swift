import PDFCore
import Testing

struct PDFProtectionTests {
    @Test func limitsNeedAPasswordOfTheirOwn() throws {
        let simple = try PDFPasswords(opening: "a")
        #expect(simple.permissions == .all)
        #expect(simple.changing == nil)
        #expect(try PDFPasswords(opening: nil, changing: "b", permissions: .printing).opening == nil)
        #expect(throws: PDFError.passwordRequired) { try PDFPasswords(opening: "", changing: nil) }
        #expect(throws: PDFError.ownerPasswordRequired) { try PDFPasswords(opening: "a", permissions: .printing) }
        #expect(throws: PDFError.passwordsAreEqual) {
            try PDFPasswords(opening: "a", changing: "a", permissions: .printing)
        }
    }

    @Test func refusesWhatTheFormatWouldCutOff() throws {
        #expect(try PDFPasswords(opening: String(repeating: "я", count: 63)).opening?.utf8.count == 126)
        #expect(throws: PDFError.passwordTooLong) { try PDFPasswords(opening: String(repeating: "я", count: 64)) }
        #expect(throws: PDFError.passwordTooLong) {
            try PDFPasswords(opening: "a", changing: String(repeating: "a", count: 128))
        }
    }

    @Test(arguments: [
        ("пароль", "пароль"), ("ge\u{6E}\u{303}es\u{327}", "ge\u{F1}e\u{15F}"), ("1\u{A0}2\u{3000}3", "1 2 3"),
        ("\u{FF11}\u{FF12}", "12"), ("a\u{200B}b\u{AD}c", "abc"), ("\u{1112}\u{1161}\u{11AB}", "\u{D55C}"),
    ])
    func bringsPasswordsIntoOneForm(typed: String, expected: String) throws {
        // Swift takes two forms of the same letter for equal, so the test compares bytes.
        let typedBytes = Array(typed.utf8), expectedBytes = Array(expected.utf8)
        #expect(try Array(#require(PDFPassword.prepared(typed)).utf8) == expectedBytes)
        let forms = PDFPassword.forms(of: typed).map { Array($0.utf8) }
        #expect(forms == (typedBytes == expectedBytes ? [typedBytes] : [typedBytes, expectedBytes]))
    }

    /// Apple's apps take letters apart, all others put them together.
    @Test func knowsTheFormOfApple() throws {
        let password = "A\u{E7}ar \u{D55C}", apart = "Ac\u{327}ar \u{1112}\u{1161}\u{11AB}"
        #expect(PDFPassword.forms(of: password).map { Array($0.utf8) } == [Array(password.utf8), Array(apart.utf8)])

        let one = try PDFPasswords(opening: password), two = try PDFPasswords(opening: password, changing: "a")
        #expect(Array(one.second.utf8) == Array(apart.utf8) && !one.isUnknownToApple)
        #expect(two.second == "a" && two.isUnknownToApple)
        #expect(try !PDFPasswords(opening: "\u{43F}\u{430}\u{440}", changing: "a").isUnknownToApple)
    }

    @Test func anEmptyPasswordIsNone() {
        #expect(PDFPassword.prepared(nil) == nil)
        #expect(PDFPassword.prepared("") == nil)
        #expect(PDFPassword.prepared("\u{200B}") == nil)
        #expect(PDFPassword.forms(of: nil) == [""])
    }

    @Test func theOwnerMayDoEverything() {
        let limited = PDFProtection(cipher: .aes256, permissions: [.printing, .copying], isOwner: false)
        #expect(limited.allows(.copying))
        #expect(!limited.allows([.copying, .editing]))
        #expect(PDFProtection(cipher: .aes256, permissions: [], isOwner: true).allows(.editing))
    }

    @Test(arguments: [
        PDFError.cannotOpen, .damaged, .passwordRequired, .wrongPassword, .passwordTooLong, .ownerPasswordRequired,
        .passwordsAreEqual, .unsupported, .tooMuchMemory, .noSpace, .cannotWrite, .notProtected,
    ])
    func everyErrorHasAMessage(error: PDFError) {
        #expect(error.errorDescription?.hasSuffix(".") == true)
    }
}
