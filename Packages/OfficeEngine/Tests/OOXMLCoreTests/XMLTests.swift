import Foundation
import Testing
@testable import OOXMLCore

struct XMLTests {
    private static let word = "http://schemas.openxmlformats.org/wordprocessingml/2006/main"
    private static let sheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let references = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"

    private func parse(_ text: String) throws -> XMLElement { try XMLElement(Data(text.utf8)) }

    private func write(_ element: XMLElement) -> String {
        String(String(decoding: element.data, as: UTF8.self).split(separator: "\n", maxSplits: 1)[1])
    }

    @Test func keepsEverythingInItsOrder() throws {
        let text = """
        <w:p xmlns:w="\(Self.word)" w:rsidR="00A1" a="1"><!-- Bellik --><w:r>\
        <w:t xml:space="preserve"> Türkmen ň </w:t>\
        </w:r>
          <?go on?><w:unknown z="2" b="3"/><w:r><w:t>한국어 &amp; Русский &lt;3</w:t></w:r></w:p>
        """
        let element = try parse("<?xml version=\"1.0\"?>\r\n<!-- a -->\n" + text + "\n<!-- b -->")
        #expect(write(element) == text)
        #expect(element.all("w:r").map { $0.first("w:t")?.text } == [" Türkmen ň ", "한국어 & Русский <3"])
        #expect(element.attributes.map(\.name) == ["xmlns:w", "w:rsidR", "a"])
        #expect(element.at("w:r", "w:t")?["xml:space"] == "preserve")
        #expect(element.at("w:r", "w:x") == nil && element["b"] == nil)
        #expect(element.descendants("w:t").count == 2)
    }

    @Test func readsAllWaysToWriteACharacter() throws {
        let element = try parse("<a b='&quot;&#x41;&#66;&apos;\n\tx'>&gt;<![CDATA[<b> & ]]>&#xAC00;\r\n\rz</a>")
        #expect(element["b"] == "\"AB'  x")
        #expect(element.text == "><b> & 가\n\nz")
    }

    @Test func writesOnlyWhatOfficeAccepts() throws {
        let element = XMLElement(
            "a", ["b": "1\n2\t\"<&>", "c": nil], [XMLElement("d", [], [.text("x\u{0}\u{1F}\ry\tz")])]
        )
        #expect(write(element) == "<a b=\"1&#10;2&#9;&quot;&lt;&amp;&gt;\"><d>x&#13;y\tz</d></a>")
        #expect(try XMLElement(element.data)["b"] == "1\n2\t\"<&>")
    }

    @Test func usesTheNamesOfOffice() throws {
        let sheet = try parse("""
        <x:worksheet xmlns:x="\(Self.sheet)" xmlns:q="\(Self.references)"><x:row r="1"><x:c q:id="7"/></x:row>\
        <y:ext xmlns:y="other"><y:a/></y:ext></x:worksheet>
        """)
        #expect(sheet.name == "worksheet" && sheet["xmlns"] == Self.sheet)
        #expect(sheet.at("row", "c")?["r:id"] == "7")
        #expect(sheet.first("y:ext")?.first("y:a") != nil)

        let strict = try parse("""
        <document xmlns="http://purl.oclc.org/ooxml/wordprocessingml/main" \
        xmlns:n="http://purl.oclc.org/ooxml/wordprocessingml/main">\
        <body><p n:id="1"/></body></document>
        """)
        #expect(strict.name == "w:document")
        #expect(strict.at("w:body", "w:p")?["w:id"] == "1")
        // What is written has the same meaning again.
        #expect(try XMLElement(strict.data) == strict)
        #expect(try XMLElement(sheet.data) == sheet)
    }

    @Test func leavesPrefixesAloneThatMeanSomethingElse() throws {
        let element = try parse("<x:a xmlns:x=\"\(Self.word)\" xmlns:w=\"other\"><w:b/><x:c/></x:a>")
        #expect(element.name == "x:a" && element.first("w:b") != nil && element.first("x:c") != nil)
        let twice = try parse("<a:a xmlns:a=\"\(Self.word)\" xmlns:w=\"\(Self.word)\"><a:b/><w:b/></a:a>")
        #expect(twice.name == "w:a" && twice.all("w:b").count == 2)
        // The name ends with the element that has declared it.
        let short = try parse("<o><x:a xmlns:x=\"\(Self.word)\"/><x:a xmlns:x=\"other\"/></o>")
        #expect(short.elements.map(\.name) == ["w:a", "x:a"])
    }

    @Test(arguments: [
        "", " ", "<", "<a", "<a>", "<a></b>", "</a>", "<a/><b/>", "<a b/>", "<a b=c/>", "<a b=\"c/>", "a<a/>", "<a/>b",
        "<a>&nbsp;</a>", "<a>&#xD800;</a>", "<a>&", "<a>&amp</a>", "<a><!-- </a>", "<a><![CDATA[</a>", "<a /b>",
        "<?xml",
        "<!DOCTYPE a [<!ENTITY b SYSTEM \"file:///etc/passwd\">]><a>&b;</a>", "<a><!ELEMENT b></a>",
    ])
    func refusesWhatIsNoXML(text: String) {
        #expect(throws: XMLError.self) { try parse(text) }
    }

    @Test func refusesEndlessDepth() throws {
        let deep = String(repeating: "<a>", count: 100_000)
        #expect(throws: XMLError.tooDeep) { try parse(deep) }
        let fine = String(repeating: "<a>", count: 500) + String(repeating: "</a>", count: 500)
        #expect(try XMLElement(parse(fine).data) == parse(fine))
    }

    @Test func readsOtherEncodings() throws {
        let text = "<?xml version=\"1.0\" encoding=\"UTF-16\"?><a>Öňki 가</a>"
        let bigEndian = try #require(text.data(using: .utf16BigEndian))
        let little = try #require(text.data(using: .utf16LittleEndian))
        let marked = [
            Data([0xFF, 0xFE]) + little, Data([0xFE, 0xFF]) + bigEndian, Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8),
        ]
        for data in [bigEndian, little] + marked {
            #expect(try XMLElement(data).text == "Öňki 가")
        }
    }

    /// Damaged files must end in an error, not in a crash.
    @Test func survivesDamage() {
        let text = "<a xmlns:x=\"\(Self.word)\"><x:b c='1&amp;'>t<!--n--><![CDATA[q]]></x:b><?p?><x:d/></a>"
        var random = SplitMix(seed: 7), readable = 0
        for _ in 0..<3000 {
            var bytes = Array(text.utf8)
            for _ in 0...Int.random(in: 0..<3, using: &random) {
                let place = Int.random(in: 0..<bytes.count, using: &random)
                switch Int.random(in: 0..<3, using: &random) {
                case 0: bytes.remove(at: place)
                case 1: bytes[place] = UInt8.random(in: 0...255, using: &random)
                default: bytes.insert(bytes[Int.random(in: 0..<bytes.count, using: &random)], at: place)
                }
            }
            if (try? XMLElement(Data(bytes))) != nil { readable += 1 }
        }
        #expect(readable > 0 && readable < 3000)
    }

    @Test func putsNewElementsWhereTheSchemaWantsThem() throws {
        let order = ["w:rPr", "w:b", "w:i", "w:color", "w:sz"]
        let element = try parse("<w:rPr><w:b/><w:x/><w:sz w:val=\"20\"/></w:rPr>")
        let changed = element.setting(XMLElement("w:color", ["w:val": "FF0000"]), order: order)
            .setting(XMLElement("w:sz", ["w:val": "28"]), order: order).setting(XMLElement("w:u"), order: order)
        #expect(changed.elements.map(\.name) == ["w:b", "w:x", "w:color", "w:sz", "w:u"])
        #expect(changed.first("w:sz")?["w:val"] == "28")
        #expect(changed.removing("w:b").removing("w:none").elements.count == 4)
        let toggled = changed.changing("w:i", order: order) { _ in XMLElement("w:i") }.changing("w:sz") { _ in nil }
        #expect(toggled.elements.map(\.name) == ["w:b", "w:x", "w:i", "w:color", "w:u"])
        #expect(toggled.changing("w:color") { var copy = $0; copy["w:val"] = nil; copy["a"] = "b"; return copy }
            .first("w:color")?.attributes == [XMLAttribute("a", "b")])
    }

    /// A table with 100,000 cells must open in a moment.
    @Test func isQuick() throws {
        var writer = XMLWriter()
        writer.start("worksheet", [XMLAttribute("xmlns", Self.sheet)])
        for row in 1...10_000 {
            writer.start("row", [XMLAttribute("r", "\(row)")])
            for column in 0..<10 {
                writer.start("c", [XMLAttribute("r", "A\(row)"), XMLAttribute("s", "1")])
                writer.start("v")
                writer.text("\(row * column)")
                writer.end("v")
                writer.end("c")
            }
            writer.end("row")
        }
        writer.end("worksheet")
        let data = writer.data
        let clock = ContinuousClock()
        var count = 0
        let time = try clock.measure {
            var scanner = XMLScanner(data)
            while let token = try scanner.next() { if case .start("c", _, _) = token { count += 1 } }
        }
        #expect(count == 100_000)
        print("MEASURE \(data.count) bytes of XML in \(time)")
    }
}

/// Always the same random numbers.
struct SplitMix: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
