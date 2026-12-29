import Testing
import TextCore

struct SearchableTextTests {
    private func found(_ phrase: String, in text: String) -> [String] {
        SearchableText(text).ranges(of: SearchableText.Phrase(phrase)).map { range in
            String(decoding: Array(text.utf16)[range], as: UTF16.self)
        }
    }

    @Test(arguments: [
        ("turkmence", "Bu Türkmençe we TÜRKMENÇE.", ["Türkmençe", "TÜRKMENÇE"]),
        ("договор  о сотрудничестве", "Проект договора. Договор о\nсотрудничестве", ["Договор о\nсотрудничестве"]),
        ("공화국", "대한민국은 민주공\n화국이다", ["공\n화국"]),
        ("cooperation", "for co-\noperation and co\u{AD}operation", ["co-\noperation", "co\u{AD}operation"]),
        ("co-operation", "a co-\r\noperation", ["co-\r\noperation"]),
        ("there", "the\nresult", []),
        ("final", "The ﬁnal text", ["ﬁnal"]),
        ("aa", "aaaaa", ["aa", "aa"]),
        ("ﾎｰﾑ", "ホーム", ["ホーム"]),
        ("e\u{301}te\u{301}", "l'été", ["été"]),
        ("a b", "a \t\n  b, a  b", ["a \t\n  b", "a  b"]),
        ("🇹🇲", "🇰🇷🇹🇲", ["🇹🇲"]),
        (" \n", "a b", []),
        ("x", "", []),
    ])
    func findsPhrases(phrase: String, text: String, expected: [String]) {
        #expect(found(phrase, in: text) == expected)
    }

    @Test func stopsAtTheLimit() {
        #expect(SearchableText("a a a a").ranges(of: SearchableText.Phrase("a"), limit: 2) == [0..<1, 2..<3])
    }

    @Test func shortensAnEndlessPhrase() {
        let text = String(repeating: "a", count: 2_000)
        #expect(SearchableText(text).ranges(of: SearchableText.Phrase(text)).count == 4)
    }

    @Test func excerptsShowThePlace() throws {
        let before = String(repeating: "слово ", count: 40), after = String(repeating: ", 가나다", count: 90)
        let text = before + "Договор о\nсотрудничестве" + after
        let phrase = SearchableText.Phrase("договор о сотрудничестве")
        let place = try #require(SearchableText(text).ranges(of: phrase).first)
        let excerpt = Excerpt(of: text, around: place)
        #expect(excerpt.pieces.count == 3)
        #expect(excerpt.pieces[1] == Excerpt.Piece("Договор о сотрудничестве", isMatch: true))
        #expect(excerpt.text.hasPrefix("…слово"))
        #expect(excerpt.text.contains("слово Договор"))
        #expect(excerpt.text.hasSuffix("…"))
        #expect(excerpt.text.count < 170)
        #expect(Excerpt(of: "Haýyş", around: 0..<5).pieces == [Excerpt.Piece("Haýyş", isMatch: true)])
    }
}
