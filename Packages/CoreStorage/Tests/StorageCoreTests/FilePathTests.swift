import Foundation
import StorageCore
import Testing

struct FilePathTests {
    @Test func placeSurvivesAsText() {
        let id = UUID()
        #expect(Place(Place.workspace.description) == .workspace)
        #expect(Place(Place.outside(id).description) == .outside(id))
        #expect(Place("somewhere") == nil)
    }

    @Test func survivesAsJSON() throws {
        let marks = [
            FilePath(.workspace, ["Türkmençe", "çözgüt.docx"]):
                FileMarks(isFavourite: true, tags: [Tag(id: 1, name: "Möhüm", color: .red)]),
            FilePath(.outside(UUID()), ["문서"]): FileMarks.none,
        ]
        let data = try JSONEncoder().encode(marks)
        #expect(try JSONDecoder().decode([FilePath: FileMarks].self, from: data) == marks)
        #expect(throws: DecodingError.self) {
            try JSONDecoder().decode(Place.self, from: Data("\"elsewhere\"".utf8))
        }
    }

    @Test(arguments: ["Türkmençe/çözgüt.txt", "Документы/ёжик.txt", "문서/보고서.txt"])
    func treatsBothUnicodeFormsAsOnePath(string: String) {
        let composed = FilePath(.workspace, string: string.precomposedStringWithCanonicalMapping)
        let split = FilePath(.workspace, string: string.decomposedStringWithCanonicalMapping)
        #expect(composed == split)
        #expect(Array(composed.key.utf8) == Array(split.key.utf8))
    }

    /// Archives can hold such names.
    @Test func splitsBeforeAnAccent() {
        let path = FilePath(.workspace, ["a", "\u{301}b"])
        #expect(FilePath(.workspace, string: path.string) == path)
        #expect(FilePath(.workspace, string: path.key).components.count == 2)
    }

    @Test func knowsParentAndName() {
        let path = FilePath(.workspace, string: "a/b.txt")
        #expect(path.name == "b.txt")
        #expect(path.parent == FilePath(.workspace, ["a"]))
        #expect(path.parent?.parent == FilePath())
        #expect(FilePath().parent == nil)
        #expect(FilePath().isRoot)
        #expect(path.url(in: URL(fileURLWithPath: "/root")).path == "/root/a/b.txt")
    }

    @Test func followsItsFolder() {
        let annex = FilePath(.workspace, ["Annex"])
        let target = FilePath(.outside(UUID()), ["Old", "Annex"])
        #expect(annex.moved(from: annex, to: target) == target)
        #expect(annex.appending("1.pdf").moved(from: annex, to: target) == target.appending("1.pdf"))
        // Same beginning, but a different folder.
        #expect(FilePath(.workspace, ["Annex 2", "1.pdf"]).moved(from: annex, to: target) == nil)
        #expect(!FilePath(target.place, ["Annex", "1.pdf"]).isInside(annex))
        #expect(!annex.isInside(annex))
    }
}
