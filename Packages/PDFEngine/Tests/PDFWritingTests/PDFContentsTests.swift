import Foundation
import PDFCore
@testable import PDFWriting
import Testing

/// `rich.pdf` was written by hand, with everything that a change must not destroy.
struct PDFContentsTests {
    static func sample(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: name, withExtension: "pdf", subdirectory: "Samples"))
    }

    @Test func findsPagesAndMarks() async throws {
        let contents = try await PDFChanger(drawing: PlainDrawing()).contents(of: Self.sample("rich"), password: nil)
        #expect(contents.pages.map(\.turn) == [0, 0, 90])
        #expect(contents.pages.first?.area == PDFArea(x: 0, y: 0, width: 595, height: 842))
        #expect(!contents.isSigned && !contents.hasXFA && !contents.needsLooks)
        #expect(contents.attachmentCount == 1)

        // The two links in front of it are no marks, but they count.
        #expect(contents.marks.count == 1)
        let mark = try #require(contents.marks.first)
        #expect(mark.origin == PDFMark.Origin(page: PDFPageID(1), index: 2))
        #expect(mark.content == .highlight([PDFArea(x: 72, y: 717, width: 258, height: 15)]))
        #expect(mark.color == PDFColor(red: 1, green: 0.9, blue: 0.2, opacity: 0.6))
        #expect(mark.hasLook)
    }

    @Test func readsTheFieldsOfAForm() async throws {
        let form = try await PDFChanger(drawing: PlainDrawing()).contents(of: Self.sample("rich"), password: nil).form
        #expect(form.fields.map(\.name) == ["name", "agree", "size", "country", "topics", "date", "signature"])
        let fields = Dictionary(uniqueKeysWithValues: form.fields.map { ($0.name, $0) })

        let name = try #require(fields["name"])
        #expect(name.title == "Full name" && name.isRequired && !name.isReadOnly && !name.isCalculated)
        #expect(name.kind == .text(isMultiline: false, limit: 40))
        #expect(name.places.count == 1 && name.places[0].page == 0 && name.places[0].choice == nil)
        #expect(name.places[0].style.text == PDFTextStyle(font: "Helv", size: 12))
        #expect(name.places[0].style.borderColor != nil && name.places[0].style.background == nil)
        #expect(name.objects == [PDFObjectID(21)])

        #expect(fields["agree"]?.kind == .checkbox(on: "Yes"))
        #expect(fields["agree"]?.places.first?.hasLook == true)
        #expect(fields["size"]?.kind == .radio([
            PDFField.Option(value: "small", title: "small"), PDFField.Option(value: "large", title: "large"),
        ]))
        #expect(fields["size"]?.places.map(\.choice) == ["small", "large"])
        #expect(fields["size"]?.places.map(\.object) == [PDFObjectID(24), PDFObjectID(25)])
        #expect(fields["size"]?.objects == [PDFObjectID(23)])
        #expect(fields["country"]?.kind == .list(
            ["Turkmenistan", "Korea", "Russia"].map { PDFField.Option(value: $0, title: $0) }, canType: false
        ))
        #expect(fields["topics"]?.kind == .list([
            PDFField.Option(value: "e", title: "Energy"), PDFField.Option(value: "t", title: "Trade"),
            PDFField.Option(value: "c", title: "Culture"),
        ], canType: false, isListBox: true))
        #expect(fields["date"]?.kind == .date(format: "dd.mm.yyyy"))
        #expect(fields["signature"]?.kind == .signature)
        #expect(form.fields.allSatisfy { $0.value.isEmpty })
    }

    @Test func understandsTheFormatsOfAcrobat() {
        #expect(PDFFieldScript("AFDate_Format(2);")?.kind == .date(format: "mm/dd/yy"))
        #expect(PDFFieldScript("AFDate_FormatEx('d mmmm yyyy')")?.kind == .date(format: "d mmmm yyyy"))
        #expect(PDFFieldScript("AFNumber_Format(2, 0, 0, 0, \"$\", true);")?.kind
            == .number(PDFNumberFormat(decimals: 2, separator: ",", currency: "$", isCurrencyFirst: true)))
        #expect(PDFFieldScript("AFNumber_Format(1, 2, 0, 0, \" \\u20ac\", false);")?.kind
            == .number(PDFNumberFormat(decimals: 1, separator: ".", point: ",", currency: " \u{20AC}")))
        for script in ["", "AFDate_FormatEx(", "AFDate_Format(99)", "app.alert(1)"] {
            #expect(PDFFieldScript(script) == nil)
        }
    }

    @Test func writesTheSyntaxOfPDF() {
        let value = PDFValue.dictionary([
            "B": .array([.integer(3), .number(0.5), .number(-12), .number(.nan), .number(1e-9), .bool(true)]),
            "A": .name("Ja#2Cwohl"), "C": .text("ň)"), "D": .bytes("a\u{E4}"),
        ])
        #expect(value.syntax == "<</A /Ja#2Cwohl /B [3 0.5 -12 0 0 true] /C <FEFF01480029> /D <61C3A4>>>")
        #expect(PDFValue.decodedName("Ja#2cwohl#20#ec#98#88") == "Ja,wohl \u{C608}")
        #expect(PDFValue.decodedName("50#") == "50#")
    }

    @Test func readsColours() {
        #expect(PDFColor(components: []) == nil && PDFColor(components: [1, 0]) == nil)
        #expect(PDFColor(components: [0, 1, 1, 0]) == PDFColor(red: 1, green: 0, blue: 0))
        #expect(PDFTextStyle(operators: "0 0 1 rg /TiBo 0 Tf") == PDFTextStyle(
            font: "TiBo", color: PDFColor(red: 0, green: 0, blue: 1)
        ))
        #expect(PDFTextStyle(font: "TiBo").isBold && PDFTextStyle(font: "TiBo").hasSerifs)
        #expect(PDFTextStyle(font: "Cour").isMonospaced && !PDFTextStyle(font: "Helv").isBold)
    }
}
