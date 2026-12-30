@testable import ArchiveCore
import Testing

struct NameEncodingTests {
    /// The bytes were made with Python, so the test does not trust the code it checks.
    @Test(arguments: [
        (NameEncoding.unicode, "ebb3b4eab3a0ec849c2054c3bc726b6d656ec3a7652e747874", "보고서 Türkmençe.txt"),
        (NameEncoding.korean, "bab8b0edbcad2028c3d6c1be292e747874", "보고서 (최종).txt"),
        (NameEncoding.russianDOS, "84aea3aea2aee020fc20352e706466", "Договор № 5.pdf"),
        (NameEncoding.russianWindows, "d1eff0e0e2eae020ee20eff0eee5eaf2e52e646f6378", "Справка о проекте.docx"),
        (NameEncoding.turkmen, "b86572746e616d6120ec617a677920e520a72e646f63", "Şertnama ýazgy ň ž.doc"),
        (NameEncoding.turkish, "6465a7699f696b6c696b208d20982e747874", "değişiklik ı İ.txt"),
        (NameEncoding.western, "9a6265727369636874206d6f648a6c652e706466", "Übersicht modèle.pdf"),
        (NameEncoding.japanese, "95f18d908f9182c582b72e747874", "報告書です.txt"),
        (NameEncoding.chinese, "bacfcdacb1a8b8e62e747874", "合同报告.txt"),
    ])
    func decodes(encoding: NameEncoding, hex: String, expected: String) {
        #expect(encoding.decode(bytes(hex)) == expected)
    }

    @Test func refusesBytesThatMakeNoSense() {
        #expect(NameEncoding.unicode.decode([0x41, 0xBA, 0xB8]) == nil)
        #expect(NameEncoding.korean.decode([0xE0, 0x2E]) == nil)
    }
}

/// "bab8" becomes [0xBA, 0xB8].
func bytes(_ hex: String) -> [UInt8] {
    let digits = hex.compactMap(\.hexDigitValue)
    return stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) }
}
