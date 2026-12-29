import Foundation
import TextCore
import Testing

struct PlainTextTests {
    struct Case: Sendable {
        let encoding: String.Encoding
        let text: String
        let hex: String
    }

    /// The bytes were made with Python.
    static let cases: [Case] = [
        Case(
            encoding: .windowsCP1250,
            text: "Türkmenistanyň Daşary işler ministrligi\r\nŞertnama ýazgysy, Aşgabat şäheri",
            hex: "54fc726b6d656e697374616e79f2204461ba6172792069ba6c6572206d696e697374726c6967690d0a"
                + "aa6572746e616d6120fd617a677973792c2041ba676162617420bae468657269"
        ),
        Case(
            encoding: .windowsCP1254,
            text: "Türkiye Cumhuriyeti Dışişleri Bakanlığı\r\nİşbirliği anlaşması değişikliği",
            hex: "54fc726b6979652043756d68757269796574692044fdfe69fe6c6572692042616b616e6cfdf0fd0d0a"
                + "ddfe6269726c69f06920616e6c61fe6d6173fd206465f069fe696b6c69f069"
        ),
        Case(
            encoding: .windowsCP1251, text: "Справка о проекте\r\nДоговор № 5 «О сотрудничестве»",
            hex: "d1eff0e0e2eae020ee20eff0eee5eaf2e50d0ac4eee3eee2eef020b9203520abce20f1eef2f0f3e4ede8f7e5f1f2e2e5bb"
        ),
        Case(
            encoding: .russianDOS, text: "Протокол встречи\r\nСЧЁТ за услуги",
            hex: "8fe0aee2aeaaaeab20a2e1e2e0a5e7a80d0a9197f09220a7a020e3e1abe3a3a8"
        ),
        Case(
            encoding: .korean, text: "회의록: 제1차 협의\r\n안건 1. 예산 (최종)",
            hex: "c8b8c0c7b7cf3a20c1a631c2f720c7f9c0c70d0abec8b0c720312e20bfb9bbea2028c3d6c1be29"
        ),
        Case(
            encoding: .windowsCP1252, text: "Modèle réduit, déjà vu\r\nÜbersicht über Größe",
            hex: "4d6f64e86c652072e9647569742c2064e96ae02076750d0adc626572736963687420fc626572204772f6df65"
        ),
    ]

    @Test(arguments: cases)
    func readsOldEncodings(example: Case) {
        #expect(PlainText.decode(data(example.hex)) == example.text)
    }

    @Test func readsUnicode() {
        let text = "보고서 Türkmençe Отчёт"
        let utf8 = Data(text.utf8)
        #expect(PlainText.decode(utf8) == text)
        #expect(PlainText.decode(data("efbbbf") + utf8) == text)
        #expect(PlainText.decode(data("fffef4bce0ac1cc120004100")) == "보고서 A")
        #expect(PlainText.decode(data("feff041e044204470451044200200031")) == "Отчёт 1")
        #expect(PlainText.decode(Data()) == "")
    }

    @Test func readsUnicodeWithoutAMark() {
        #expect(PlainText.decode(data("f4bce0ac1cc120004100")) == "보고서 A")
        #expect(PlainText.decode(data("041e044204470451044200200031")) == "Отчёт 1")
    }

    @Test func refusesFilesThatAreNoText() {
        #expect(PlainText.decode(Data((0..<200).map { UInt8($0) })) == nil)
        #expect(PlainText.decode(data("504b0304140000000800000021")) == nil)
    }

    /// Only the beginning of a large file is read, so the last character can be cut in two.
    @Test func survivesACutEnd() throws {
        let russian = String(repeating: "Справка о проекте. ", count: 20)
        let text = try #require(PlainText.decode(Data(russian.utf8).dropLast(2)))
        #expect(text.hasPrefix(russian.dropLast(2)))

        let korean = data(Self.cases[4].hex)
        let lines = data(String(repeating: "c8b8c0c7b7cf0a", count: 40))
        let cut = try #require(PlainText.decode(lines + korean.prefix(3)))
        #expect(cut.hasPrefix("회의록\n회의록\n"))
    }

    /// One wrong byte must not turn the whole text into something else.
    @Test func survivesDamage() throws {
        let line = "c8b8c0c7b7cf0a"
        let text = try #require(PlainText.decode(data(String(repeating: line, count: 30) + "31c820320a" + line)))
        #expect(text.hasPrefix("회의록\n"))
        #expect(text.hasSuffix("1 2\n회의록"))

        let russian = String(repeating: "Справка ", count: 10)
        let damaged = try #require(PlainText.decode(Data(russian.utf8) + [0xFF] + Data(russian.utf8)))
        #expect(damaged.hasPrefix(russian))
        #expect(damaged.hasSuffix(russian))
    }

    /// A table can be one line of several megabytes.
    @Test func findsTheEncodingOfAVeryLongLine() throws {
        let text = try #require(PlainText.decode(data(String(repeating: "31c8b8c0c7b7cf20", count: 5_000))))
        #expect(text.hasPrefix("1회의록 1회의록 "))
        #expect(text.count == 25_000)
    }

    /// "bab8" becomes two bytes.
    private func data(_ hex: String) -> Data {
        let digits = hex.compactMap(\.hexDigitValue)
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(digits[$0] << 4 | digits[$0 + 1]) })
    }
}
