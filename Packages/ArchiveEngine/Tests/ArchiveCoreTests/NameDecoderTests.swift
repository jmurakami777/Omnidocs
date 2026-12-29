@testable import ArchiveCore
import Testing

struct NameDecoderTests {
    /// The bytes were made with Python.
    @Test(arguments: [
        (NameEncoding.korean, ["보고서.txt"],
         ["bab8b0edbcad2e747874"]),
        (NameEncoding.korean, ["2026년 예산안 (최종).xlsx", "회의록/제1차 회의.hwp"],
         ["32303236b3e220bfb9bbeabec82028c3d6c1be292e786c7378", "c8b8c0c7b7cf2fc1a631c2f720c8b8c0c72e687770"]),
        (NameEncoding.russianDOS, ["Справка о проекте.docx"],
         ["91afe0a0a2aaa020ae20afe0aea5aae2a52e646f6378"]),
        (NameEncoding.russianDOS, ["ДОГОВОР.pdf", "акт.doc"],
         ["848e838e828e902e706466", "a0aae22e646f63"]),
        (NameEncoding.russianWindows, ["Справка о проекте.docx"],
         ["d1eff0e0e2eae020ee20eff0eee5eaf2e52e646f6378"]),
        (NameEncoding.russianWindows, ["ДОГОВОР.pdf", "договоры.doc"],
         ["c4cec3cec2ced02e706466", "e4eee3eee2eef0fb2e646f63"]),
        (NameEncoding.turkmen, ["Şertnama ýazgy.doc", "Möhüm maglumat.txt"],
         ["b86572746e616d6120ec617a67792e646f63", "4d9468816d206d61676c756d61742e747874"]),
        (NameEncoding.turkmen, ["Aşgabat şäheriniň çözgüdi.pdf"],
         ["41ad676162617420ad84686572696e69e52087947a678164692e706466"]),
        (NameEncoding.turkish, ["değişiklik.txt", "ışık.pdf"],
         ["6465a7699f696b6c696b2e747874", "8d9f8d6b2e706466"]),
        (NameEncoding.western, ["Übersicht.pdf", "modèle réduit.doc"],
         ["9a62657273696368742e706466", "6d6f648a6c65207282647569742e646f63"]),
    ])
    func guessesTheEncoding(encoding: NameEncoding, names: [String], hex: [String]) {
        let stored = hex.map { StoredName(bytes: bytes($0)) }
        #expect(NameDecoder.guess(for: stored) == encoding)
        #expect(stored.map { NameDecoder.decode($0, as: encoding) } == names)
    }

    @Test func knowsUnicodeWithoutAMark() {
        let stored = ["보고서.txt", "Türkmençe.txt", "Справка.txt"].map { StoredName(bytes: Array($0.utf8)) }
        #expect(NameDecoder.guess(for: stored) == .unicode)
        #expect(NameDecoder.decode(stored[0], as: .unicode) == "보고서.txt")
    }

    @Test func hasNothingToGuessForCertainNames() {
        let plain = StoredName(bytes: Array("report.txt".utf8))
        let marked = StoredName(bytes: Array("보고서".utf8), isMarkedUTF8: true)
        #expect(NameDecoder.guess(for: [plain, marked]) == nil)
        #expect(NameDecoder.guess(for: []) == nil)
        #expect(NameDecoder.decode(plain, as: nil) == "report.txt")
        #expect(NameDecoder.decode(marked, as: .korean) == "보고서")
    }

    /// 7-Zip on Windows stores "T?rkmen?e" and puts the real name into the extra field.
    @Test func prefersTheNameInTheExtraField() {
        let raw = bytes("543f726b6d656e3f652e747874"), broken = bytes("bab8b0edbcad2e747874")
        let field = bytes("555405000102030405757012000100d6477bebb3b4eab3a0ec849c2e747874")
        #expect(StoredName(bytes: broken, extraField: field).certain == "보고서.txt")
        // The checksum belongs to another name.
        #expect(StoredName(bytes: bytes("e0e1"), extraField: field).certain == nil)
        #expect(StoredName(bytes: raw).certain == "T?rkmen?e.txt")
        let real = StoredName(bytes: raw, extraField: bytes("75701400012e4a78c654c3bc726b6d656ec3a7652e747874"))
        #expect(real.certain == "Türkmençe.txt")
    }

    @Test(arguments: ["75", "7570ffff01", "757005000100000000", "757006000200d6477b78"])
    func survivesABrokenExtraField(hex: String) {
        #expect(StoredName(bytes: [0xBA, 0xB8], extraField: bytes(hex)).certain == nil)
    }

    @Test func alwaysFindsAName() {
        #expect(!NameDecoder.decode(StoredName(bytes: [0xE0, 0x2E, 0xFF]), as: .korean).isEmpty)
        #expect(!NameDecoder.decode(StoredName(bytes: [0xFF, 0xFE], isMarkedUTF8: true), as: nil).isEmpty)
    }
}
