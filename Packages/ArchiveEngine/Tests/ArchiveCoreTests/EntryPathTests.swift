import ArchiveCore
import Foundation
import Testing

struct EntryPathTests {
    @Test(arguments: [
        ("report.docx", "report.docx"),
        ("folder/report.docx", "folder/report.docx"),
        ("folder/", "folder"),
        ("./folder//report.docx", "folder/report.docx"),
        ("folder\\report.docx", "folder/report.docx"),
        ("..report..txt", "..report..txt"),
        ("Türkmençe/çözgüt.docx", "Türkmençe/çözgüt.docx"),
        ("Документы/справка.docx", "Документы/справка.docx"),
        ("문서/보고서.docx", "문서/보고서.docx"),
    ])
    func acceptsOrdinaryPaths(raw: String, expected: String) throws {
        #expect(try EntryPath(raw).string == expected)
    }

    @Test(arguments: [
        "", ".", "/", "/etc/passwd", "\\server\\file", "../secret.txt", "folder/../../secret.txt",
        "folder\\..\\..\\secret.txt", "folder/..", "C:\\Windows\\file.txt", "c:file.txt", "bad\0name.txt",
    ])
    func rejectsPathsThatLeaveTheFolder(raw: String) {
        #expect(throws: ArchiveError.unsafePath(raw)) { try EntryPath(raw) }
    }

    @Test func seesASlashHiddenByACombiningMark() {
        let raw = "folder/\u{301}x/../../secret.txt"
        #expect(throws: ArchiveError.unsafePath(raw)) { try EntryPath(raw) }
        #expect(throws: ArchiveError.unsafePath("..\u{2F}\u{301}")) { try EntryPath("..\u{2F}\u{301}") }
    }

    @Test func rejectsNamesTheFileSystemCannotStore() {
        let longest = String(repeating: "a", count: EntryPath.maximumComponentLength)
        #expect(throws: Never.self) { try EntryPath(longest) }
        #expect(throws: ArchiveError.unsafePath(longest + "a")) { try EntryPath(longest + "a") }
    }

    @Test func joinsSplitKoreanLettersFromAppleSystems() throws {
        let split = "한글.txt".decomposedStringWithCanonicalMapping
        let path = try EntryPath(split)
        let composed = "한글.txt".precomposedStringWithCanonicalMapping
        #expect(Array(path.string.unicodeScalars) == Array(composed.unicodeScalars))
    }

    @Test func staysInsideTheTargetFolder() throws {
        let folder = URL(fileURLWithPath: "/target", isDirectory: true)
        #expect(try EntryPath("a/b.txt").url(in: folder).path == "/target/a/b.txt")
    }
}
