import Foundation
@testable import OmniDocs
import Testing

struct MicrosoftFormsTests {
    @Test(arguments: [
        ("https://forms.office.com/r/abc123", "https://forms.office.com/r/abc123"),
        ("  forms.office.com/r/abc123 ", "https://forms.office.com/r/abc123"),
        ("http://Forms.Office.com/r/a?lang=ko-KR", "https://Forms.Office.com/r/a?lang=ko-KR"),
        ("설문: <https://forms.cloud.microsoft/r/a>.\nСпасибо!", "https://forms.cloud.microsoft/r/a"),
        ("See https://example.com and forms.microsoft.com/r/b, please", "https://forms.microsoft.com/r/b"),
    ])
    func findsTheLink(text: String, link: String) {
        #expect(MicrosoftForms.link(in: text)?.absoluteString == link)
    }

    @Test(arguments: [
        "", "hello", "https://example.com/forms.office.com", "https://forms.office.com.example.com/r/a",
        "https://forms.office.com@example.com/r/a", "https://me:secret@forms.office.com/r/a",
        "https://forms.office.com:8443/r/a", "javascript://forms.office.com/%0aalert(1)", "file:///forms.office.com",
    ])
    func refusesOtherLinks(text: String) {
        #expect(MicrosoftForms.link(in: text) == nil)
    }

    @Test func showsOnlyEncryptedPages() throws {
        func decide(_ link: String, isWhole: Bool = true) throws -> MicrosoftForms.Decision {
            MicrosoftForms.decision(for: try #require(URL(string: link)), isWhole: isWhole)
        }
        #expect(try decide(MicrosoftForms.start) == .show)
        #expect(try decide("https://login.example.org/sign-in") == .show)
        #expect(try decide("http://forms.office.com/") == .refuse)
        #expect(try decide("ms-excel:ofe|u|https://example.com") == .refuse)
        #expect(try decide("file:///etc/passwd") == .refuse)
        #expect(try decide("mailto:a@example.com") == .askToLeave)
        #expect(try decide("mailto:a@example.com", isWhole: false) == .refuse)
        #expect(try decide("data:text/html,hello") == .refuse)
        #expect(try decide("blob:https://forms.office.com/1", isWhole: false) == .show)
        #expect(try decide("about:blank") == .show)
    }
}
