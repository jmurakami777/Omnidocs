import StorageCore
import StorageTestSupport
import Testing

struct TextSourceTests {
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
