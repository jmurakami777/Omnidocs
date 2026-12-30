import PDFCore
import Testing

struct PDFRedactionTests {
    @Test func findsWordsThatAreLeft() {
        let pages = ["Öwezowyň çykyşy, 12345-678", "김민수는 서울에 있다. Иванову", "nothing but the rest"]
        let texts = [
            PDFSideText(key: "Title", text: "Hasabat: ÖWEZOW"), PDFSideText(key: "Contents", text: "see Öwezow"),
            PDFSideText(key: "Contents", text: "öwezow again"), PDFSideText(key: "Unknown", text: "12345"),
        ]
        let found = PDFLeftover.all(
            ["Öwezow A. (12345),", "김민수 Иванов the rest", "Öwezow", "secret nowhere"], pages: pages, sideTexts: texts
        )
        #expect(found.map(\.word) == ["Öwezow", "12345", "김민수", "Иванов"])
        #expect(found.map(\.pages) == [[0], [0], [1], [1]])
        #expect(found[0].places == ["a comment", "the information about the document"])
        #expect(found[1].places == ["a hidden part of the file"] && found[2].places.isEmpty)
        #expect(PDFLeftover.all([], pages: pages, sideTexts: texts).isEmpty)
    }

    @Test func saysWhereTheyAre() {
        let one = PDFLeftover(word: "Öwezow", pages: [2], places: ["a comment"])
        #expect(one.text { "\($0 + 1)" } == "\"Öwezow\" on page 3 and in a comment")
        let many = PDFLeftover(word: "a", pages: Array(0..<9), places: [])
        #expect(many.text { "\($0 + 1)" } == "\"a\" on pages 1, 2, 3, 4, 5, others")
        let places = ["Title", "V", "UF", "RC", "X"].map { PDFSideText(key: $0, text: "").place }
        #expect(Set(places).count == 5)
    }
}
