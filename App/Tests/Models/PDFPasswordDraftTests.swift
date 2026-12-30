@testable import OmniDocs
import PDFCore
import Testing

struct PDFPasswordDraftTests {
    @Test func checksWhatWasTyped() throws {
        var draft = PDFPasswordDraft()
        #expect(draft.problem == "Enter a password.")
        draft.opening = "açar"
        #expect(draft.problem == "The two passwords are different.")
        draft.openingAgain = "açar"
        #expect(draft.problem == nil && draft.warning == nil)
        #expect(try draft.passwords() == PDFPasswords(opening: "açar"))

        draft.isLimited = true
        #expect(draft.problem == "Enter a password for changes.")
        draft.changing = "ключ"
        #expect(draft.problem == "The two passwords are different.")
        draft.changingAgain = "ключ"
        #expect(draft.problem == nil)
        #expect(draft.warning?.contains("Adobe Acrobat") == true)
        draft.changing = "açar"
        draft.changingAgain = "açar"
        #expect(draft.problem == PDFError.passwordsAreEqual.localizedDescription)

        // Everyone may open it, but not change it.
        draft = PDFPasswordDraft(isLimited: true, changing: "a", changingAgain: "a")
        #expect(draft.problem == nil && draft.warning == nil)
        draft.opening = String(repeating: "회", count: 60)
        draft.openingAgain = draft.opening
        #expect(draft.problem == PDFError.passwordTooLong.localizedDescription)
    }

    @Test func choosesRights() throws {
        var draft = PDFPasswordDraft(isLimited: true, changing: "a", changingAgain: "a")
        let titles = PDFPasswordDraft.rights.filter(draft.isAllowed).map(\.title)
        #expect(titles == ["Print"])
        for right in PDFPasswordDraft.rights { draft.toggle(right) }
        let passwords = try draft.passwords()
        #expect(passwords.permissions == PDFPermissions.all.subtracting([.printing, .printingInHighQuality]))
        for right in PDFPasswordDraft.rights { draft.toggle(right) }
        #expect(draft.allowed == [.printing, .printingInHighQuality])
        // The switch decides, not what was chosen before.
        draft.isLimited = false
        draft.opening = "b"
        #expect(try draft.passwords() == PDFPasswords(opening: "b"))
    }
}
