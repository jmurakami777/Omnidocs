import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct SearchTextTests {
    @Test func splitsWhatTheUserTyped() {
        #expect(SearchQuery("  Çözgüt \n № 5 ").words == ["cozgut", "№", "5"])
        #expect(SearchQuery(" \t").isEmpty)
        #expect(SearchQuery(String(repeating: "a ", count: 500)).words.count == 20)
    }

    @Test(arguments: [
        ("ежик", true), ("Ёж", true), ("lesson ёжик", true), ("보고", false), ("", true),
    ])
    func comparesNames(typed: String, fits: Bool) {
        #expect(SearchQuery(typed).fits("Ёжик, lesson 2.docx") == fits)
    }

    @Test func excerptsMarkEveryWord() throws {
        let text = "Первая строка\nдоговора о сотрудничестве,\n  ДОГОВОР № 5"
        let excerpt = try #require(Excerpt(of: text, words: SearchQuery("договор строка").words))
        #expect(excerpt.text == "Первая строка договора о сотрудничестве, ДОГОВОР № 5")
        #expect(excerpt.pieces.filter(\.isMatch).map(\.text) == ["строка", "договор", "ДОГОВОР"])
        #expect(Excerpt(of: text, words: ["нет"]) == nil)
        #expect(Excerpt(of: "", words: ["нет"]) == nil)
    }

    @Test func excerptsAreShort() throws {
        let filler = String(repeating: "가나다 ", count: 200)
        let excerpt = try #require(Excerpt(of: filler + "보고서 " + filler, words: ["보고서"]))
        #expect(excerpt.text.hasPrefix("…"))
        #expect(excerpt.text.hasSuffix("…"))
        #expect(excerpt.text.count < 170)
        #expect(excerpt.pieces.count == 3)
    }

    // MARK: Text files

    @Test func readsTextFiles() throws {
        let folder = try TemporaryFolder()
        let source = PlainTextSource(limit: 10)
        #expect(source.fileExtensions.contains("csv"))
        #expect(try source.text(of: folder.file("a.txt", "Çözgüt")) == FileText("Çözgüt"))
        #expect(try source.text(of: folder.file("b.txt", "0123456789A")) == FileText("0123456789", isComplete: false))
        #expect(try source.text(of: folder.file("c.txt")) == FileText(""))
        #expect(try source.text(of: folder.file("d.txt", "\0\u{1}\u{2}\0\0")) == nil)
        #expect(throws: (any Error).self) { try source.text(of: folder.url.appendingPathComponent("missing.txt")) }
    }
}
