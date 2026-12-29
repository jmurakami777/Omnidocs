import Foundation
import PDFCore
import Testing
import TextCore

struct PDFFileTests {
    @Test func pagesHaveNames() {
        let info = PDFInfo(pageCount: 4, labels: ["i", "ii", "1", ""])
        #expect((0..<4).map(info.title) == ["i", "ii", "1", "4"])
        #expect(info.page(named: "II") == 1)
        #expect(info.page(named: " 1 ") == 2)
        #expect(info.page(named: "4") == 3)
        for nonsense in ["", "0", "5", "-1", "x"] { #expect(info.page(named: nonsense) == nil) }

        let plain = PDFInfo(pageCount: 2, labels: ["1", "2"])
        #expect(plain.labels == nil)
        #expect(plain.title(of: 1) == "2")
        #expect(PDFInfo(pageCount: 0).page(named: "1") == nil)
    }

    @Test func hitsKnowTheirPlace() throws {
        let text = "Ylalaşyk\nСоглашение о торговле, соглашение 협정"
        let hits = PDFHit.hits(
            of: SearchableText.Phrase("СОГЛАШЕНИЕ"), in: SearchableText(text), original: text, page: 3, limit: 9
        )
        #expect(hits.map(\.id.range) == [9..<19, 32..<42])
        #expect(hits.map(\.page) == [3, 3])
        #expect(hits[0].excerpt.text == "Ylalaşyk Соглашение о торговле, соглашение 협정")
        #expect(hits[1].excerpt.pieces.first { $0.isMatch }?.text == "соглашение")
    }

    @Test func remembersThePlace() throws {
        let memory = PDFMemory(page: 7, bookmarks: [
            PDFMemory.Bookmark(page: 9, title: "Goşundy"), PDFMemory.Bookmark(page: 2, title: "제3조"),
        ])
        #expect(memory.bookmarks.map(\.page) == [2, 9])
        #expect(try JSONDecoder().decode(PDFMemory.self, from: JSONEncoder().encode(memory)) == memory)
        #expect(memory.limited(to: 5) == PDFMemory(page: 4, bookmarks: [PDFMemory.Bookmark(page: 2, title: "제3조")]))
        #expect(memory.limited(to: 0).page == 0)
        #expect(memory.limited(to: 10) == memory)
    }

    @Test func entriesWithoutChildrenHaveNone() {
        let entry = PDFEntry(id: 0, title: "A", page: 0, children: [PDFEntry(id: 1, title: "B", page: nil)])
        #expect(entry.children?.count == 1)
        #expect(entry.children?.first?.children == nil)
    }
}
