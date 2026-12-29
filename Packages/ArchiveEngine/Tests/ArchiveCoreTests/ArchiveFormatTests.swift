import ArchiveCore
import Testing

struct ArchiveFormatTests {
    @Test(arguments: [
        ("Annex.zip", "Annex"), ("Şertnama.part01.rar", "Şertnama"), ("보고서.PART2.RAR", "보고서"), ("a.b.rar", "a.b"),
        ("x.part1.zip", "x.part1"), ("part1.rar", "part1"), (".part1.rar", "Archive"), (".zip", "Archive"),
    ])
    func namesWhatIsInside(file: String, title: String) {
        #expect(ArchiveFormat.title(of: file) == title)
    }

    @Test func knowsItsTypes() {
        #expect(ArchiveFormat.canOpen(fileExtension: "ZIP"))
        #expect(ArchiveFormat.canOpen(fileExtension: "rar"))
        #expect(!ArchiveFormat.canOpen(fileExtension: "docx"))
    }
}
