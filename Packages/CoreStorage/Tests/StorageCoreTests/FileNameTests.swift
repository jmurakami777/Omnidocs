import Foundation
import StorageCore
import Testing

struct FileNameTests {
    @Test(arguments: ["", "  ", ".hidden", "..", "a/b", "a:b", "a\0b", "/\u{301}x"])
    func rejectsNamesThatDoNotWork(typed: String) {
        #expect(throws: StorageError.invalidName) { try FileName.validated(typed) }
    }

    @Test(arguments: [
        (" report.docx\n", "report.docx"),
        ("Türkmençe çözgüt", "Türkmençe çözgüt"),
        ("Справка № 5", "Справка № 5"),
        ("보고서", "보고서"),
    ])
    func acceptsOrdinaryNames(typed: String, expected: String) throws {
        let name = try FileName.validated(typed.decomposedStringWithCanonicalMapping)
        #expect(Array(name.utf8) == Array(expected.precomposedStringWithCanonicalMapping.utf8))
    }

    @Test func countsBytesNotLetters() throws {
        let longest = String(repeating: "한", count: FileName.maximumLength / 3)
        #expect(try FileName.validated(longest) == longest)
        #expect(throws: StorageError.nameTooLong) { try FileName.validated(longest + "글") }
    }

    @Test(arguments: [
        ("report.docx", "report", "docx"),
        ("archive.tar.gz", "archive.tar", "gz"),
        ("README", "README", ""),
        (".profile", ".profile", ""),
        ("end.", "end.", ""),
    ])
    func splitsOffTheExtension(name: String, stem: String, fileExtension: String) {
        let parts = FileName.split(name)
        #expect(parts.stem == stem)
        #expect(parts.fileExtension == fileExtension)
    }

    @Test(arguments: [
        ("report.docx", "annex", "annex.docx"),
        ("report.docx", " annex.DOCX ", "annex.DOCX"),
        ("report.docx", "v1.0", "v1.0.docx"),
        ("README", "LIESMICH", "LIESMICH"),
        ("report.docx", " ", ""),
    ])
    func keepsTheExtensionWhenRenaming(name: String, typed: String, expected: String) {
        #expect(FileName.renamed(name, to: typed) == expected)
        #expect(FileName.renamed("v1.0", to: "v2", isFolder: true) == "v2")
    }

    @Test func numbersBeforeTheExtension() {
        #expect(FileName.numbered("report.docx", 1) == "report.docx")
        #expect(FileName.numbered("report.docx", 2) == "report 2.docx")
        #expect(FileName.numbered("README", 3) == "README 3")
        #expect(FileName.numbered("v1.0", 2, isFolder: true) == "v1.0 2")
    }

    @Test func shortensLongNamesAtWholeLetters() {
        let name = String(repeating: "한", count: 83) + ".pdf"
        let numbered = FileName.numbered(name, 12)
        #expect(numbered.utf8.count <= FileName.maximumLength)
        #expect(numbered == String(repeating: "한", count: 82) + " 12.pdf")
    }
}
