import Foundation
import Testing
import WebKit
@testable import OmniDocs

/// The window for Microsoft Forms, with pages of our own instead of the internet.
@MainActor
@Suite(.serialized)
struct MicrosoftFormsPageTests {
    private func wait(_ what: String, until isDone: () -> Bool) async throws {
        for _ in 0..<200 where !isDone() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(isDone(), "\(what)")
    }

    private func page(_ content: String) async throws -> MicrosoftFormsPage {
        let page = MicrosoftFormsPage()
        page.view.loadHTMLString(content, baseURL: URL(string: MicrosoftForms.start))
        try await wait("the page") { page.address != nil && !page.isLoading }
        return page
    }

    @Test func asksWhatThePageWantsToKnow() async throws {
        let page = MicrosoftFormsPage()
        page.view.loadHTMLString(
            "<script>document.title = confirm('Send?') ? 'yes' : 'no'</script>",
            baseURL: URL(string: MicrosoftForms.start)
        )
        try await wait("the question") { page.questions.question != nil }
        #expect(page.questions.question == MicrosoftFormsQuestion(
            title: "The page forms.office.com says", message: "Send?", yes: "OK"
        ))
        page.questions.answer(true)
        try await wait("the answer") { page.view.title == "yes" }
        #expect(page.address?.host == "forms.office.com" && page.problem == nil)
    }

    @Test func refusesPagesWithoutEncryption() async throws {
        let page = try await page("<a id='a' href='http://example.com/'>x</a>")
        _ = try? await page.view.evaluateJavaScript("document.getElementById('a').click()")
        try await wait("the message") { page.questions.question != nil }
        #expect(page.questions.question?.message.contains("example.com") == true)
        // The page is still there, with everything that somebody has typed.
        #expect(page.problem == nil && page.address?.host == "forms.office.com")
        #expect(try await page.view.evaluateJavaScript("document.links.length") as? Int == 1)
    }

    /// There is nothing to lose yet.
    @Test func explainsWhyThereIsNoPage() async throws {
        let page = MicrosoftFormsPage(), nowhere = try #require(URL(string: "https://nowhere.invalid/"))
        page.open(nowhere)
        try await wait("the message") { page.problem != nil }
        #expect(page.isOpen && page.questions.question == nil)
    }

    @Test func savesAFileOnlyAfterAQuestion() async throws {
        let page = try await page("<a id='a' download='../Jogaplar 답변.csv' href='data:text/csv,1'>x</a>")
        var files: [String: String] = [:]
        page.keep = { file in files[file.lastPathComponent] = try? String(contentsOf: file, encoding: .utf8) }
        _ = try? await page.view.evaluateJavaScript("document.getElementById('a').click()")
        try await wait("the question") { page.questions.question != nil }
        #expect(page.questions.question?.yes == "Save" && files.isEmpty)
        page.questions.answer(true)
        try await wait("the file") { !files.isEmpty }
        #expect(files.count == 1 && files.values.first == "1")
        #expect(files.keys.allSatisfy { !$0.contains("/") && $0.hasSuffix(".csv") })
    }

    @Test func forgetsTheSignIn() async throws {
        let page = try await page("<p>signed in</p>"), before = page.view
        await page.forget()
        #expect(!page.isOpen && page.view !== before)
    }
}
