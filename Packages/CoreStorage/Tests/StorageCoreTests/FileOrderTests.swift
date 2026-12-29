import Foundation
import StorageCore
import Testing

struct FileOrderTests {
    private static let day: TimeInterval = 86_400

    private func file(_ name: String, size: Int64 = 0, day: Double = 0, marks: FileMarks = .none) -> FileItem {
        FileItem(
            path: FilePath(.workspace, [name]),
            kind: FileKind(fileExtension: FileName.split(name).fileExtension),
            size: size,
            modified: Date(timeIntervalSince1970: day * Self.day),
            marks: marks
        )
    }

    private func folder(_ name: String) -> FileItem {
        FileItem(path: FilePath(.workspace, [name]), kind: .folder)
    }

    private func names(_ items: [FileItem], _ order: FileOrder) -> [String] {
        order.sorted(items).map(\.name)
    }

    @Test(arguments: [
        ("DOCX", FileKind.word), ("pdf", .pdf), ("csv", .sheet), ("Rar", .archive), ("hwp", .other), ("", .other),
    ])
    func recognisesKinds(fileExtension: String, kind: FileKind) {
        #expect(FileKind(fileExtension: fileExtension) == kind)
    }

    @Test func countsNumbersInNames() {
        let items = [file("Annex 10.pdf"), file("annex 2.pdf"), file("Annex 1.pdf")]
        #expect(names(items, FileOrder(.name)) == ["Annex 1.pdf", "annex 2.pdf", "Annex 10.pdf"])
        #expect(names(items, FileOrder(.name, isAscending: false)) == ["Annex 10.pdf", "annex 2.pdf", "Annex 1.pdf"])
    }

    @Test(arguments: FileOrder.Key.allCases, [true, false])
    func foldersComeFirst(key: FileOrder.Key, isAscending: Bool) {
        let items = [file("a.txt", size: 5, day: 9), folder("z"), file("b.pdf", size: 1, day: 1)]
        #expect(names(items, FileOrder(key, isAscending: isAscending)).first == "z")
    }

    @Test func startsWithNewestAndLargest() {
        let items = [file("old.txt", size: 9, day: 1), file("new.txt", size: 1, day: 2)]
        #expect(names(items, FileOrder(.date)) == ["new.txt", "old.txt"])
        #expect(names(items, FileOrder(.size)) == ["old.txt", "new.txt"])
    }

    @Test func sortsByType() {
        let items = [file("b.xlsx"), file("c.docx"), file("a.xlsx")]
        #expect(names(items, FileOrder(.kind)) == ["c.docx", "a.xlsx", "b.xlsx"])
        #expect(file("c.docx").typeName == "DOCX")
        #expect(folder("v1.0").typeName.isEmpty)
    }

    @Test func equalItemsStayInNameOrder() {
        let items = [file("c.txt"), file("a.txt"), file("b.txt")]
        #expect(names(items, FileOrder(.size, isAscending: true)) == ["a.txt", "b.txt", "c.txt"])
        #expect(names(items, FileOrder(.size, isAscending: false)) == ["a.txt", "b.txt", "c.txt"])
    }

    @Test func aSecondTapTurnsTheColumnAround() {
        let byName = FileOrder()
        #expect(byName == FileOrder(.name, isAscending: true))
        #expect(byName.selecting(.name) == FileOrder(.name, isAscending: false))
        #expect(byName.selecting(.name).selecting(.date) == FileOrder(.date, isAscending: false))
    }

    // MARK: Filter

    @Test(arguments: [
        ("turkmence", "Türkmençe çözgüt.txt"),
        ("ÇÖZGÜT", "Türkmençe çözgüt.txt"),
        ("елка", "Ёлка.txt"),
        ("고서", "보고서.txt"),
        (" ", "보고서.txt"),
    ])
    func findsNamesWithoutAccentsAndCase(text: String, name: String) {
        let item = file(name.decomposedStringWithCanonicalMapping)
        #expect(FileFilter(text: text).matching([item]) == [item])
    }

    @Test func combinesAllConditions() {
        let tag = Tag(id: 7, name: "Möhüm", color: .red)
        let wanted = file("a.pdf", marks: FileMarks(isFavourite: true, tags: [tag]))
        let items = [wanted, file("b.pdf", marks: FileMarks(isFavourite: true)), file("c.docx"), folder("a")]

        #expect(FileFilter(kinds: [.pdf, .word]).matching(items).count == 3)
        #expect(FileFilter(kinds: [.pdf], tags: [7]).matching(items) == [wanted])
        #expect(FileFilter(isFavourite: true, text: "A").matching(items) == [wanted])
        #expect(FileFilter(tags: [8]).matching(items).isEmpty)
    }

    @Test func knowsWhenItHidesFiles() {
        #expect(!FileFilter().isActive)
        #expect(!FileFilter(text: "a").isActive)
        #expect(FileFilter(kinds: [.pdf]).isActive)
    }
}
