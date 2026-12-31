import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

struct PageLookTests {
    @Test func namesStylesAndFonts() throws {
        let file = try TestWord.rich(), styles = file.paragraphStyles
        #expect(styles.contains { $0.heading == 1 && $0.look.size ?? 0 > 11 })
        #expect(Set(styles.compactMap(\.heading)).isSuperset(of: 1...6))
        #expect(styles.count { $0.heading == nil } > 0 && styles.allSatisfy { !$0.name.isEmpty })
        #expect(file.fonts.contains("Times New Roman") && file.fonts == Array(Set(file.fonts)).sorted())
        #expect(try WordFile().fonts.count >= WordFile.usualFonts.count)
    }

    private func xml(_ text: String) throws -> XMLElement { try XMLElement(Data(text.utf8)) }

    @Test func describesText() throws {
        var css = PageCSS()
        css.add(text: try xml("""
        <w:rPr><w:rFonts w:asciiTheme="majorHAnsi"/><w:b/><w:i w:val="0"/><w:caps/><w:dstrike/>\
        <w:color w:val="1f4e79"/><w:spacing w:val="30"/><w:sz w:val="25"/><w:highlight w:val="darkCyan"/>\
        <w:u w:val="single"/><w:vertAlign w:val="superscript"/></w:rPr>
        """), fonts: ThemeFonts(major: "Cambria", minor: nil))
        #expect(css.text == """
        font-family:"Cambria","Times New Roman",serif;font-size:12.5pt;font-weight:bold;font-style:normal;\
        color:#1F4E79;background-color:#008080;vertical-align:super;text-decoration-line:line-through underline;\
        text-transform:uppercase;letter-spacing:1.5pt
        """)
        #expect(PageCSS().text == nil)
    }

    /// A file can come from anybody. Nothing in it may become a rule of its own on the page.
    @Test func letsNothingThrough() throws {
        let family = PageCSS.family("Arial\";}</style><script>x()</script>")
        #expect(family == #""Arialstylescriptxscript","Helvetica Neue",sans-serif"#)
        #expect(PageCSS.family("맑은 고딕").hasPrefix("\"맑은 고딕\","))
        #expect(PageCSS.family("바탕").hasSuffix("serif") && PageCSS.family("Courier New").hasSuffix("monospace"))
        #expect(PageCSS.color("red;x:y") == nil && PageCSS.color("auto") == nil && PageCSS.color("A1b2C3") == "#A1b2C3")
        #expect(PageCSS.background("#zzzzzz") == "transparent" && PageCSS.background("blink") == "transparent")
        let border = try xml(#"<w:top w:val="single;x" w:sz="99999" w:color="url(x)"/>"#)
        #expect(PageCSS.border(border) == "12pt solid #000000")
        let thin = try xml(#"<w:top w:val="single" w:sz="4"/>"#)
        #expect(PageCSS.border(thin) == "max(0.5pt, var(--hair, 0px)) solid #000000")
        #expect(PageCSS.points(1e99) == "2000pt" && PageCSS.points(-0.125) == "-0.13pt")
    }

    @Test func mixesStyles() throws {
        let styles = WordStyles(try xml("""
        <w:styles><w:docDefaults><w:rPrDefault><w:rPr><w:sz w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr>\
        <w:spacing w:after="160" w:line="259" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>\
        <w:style w:type="paragraph" w:default="1" w:styleId="a"><w:name w:val="Normal"/><w:pPr><w:jc w:val="both"/>\
        <w:ind w:firstLine="709"/></w:pPr></w:style>\
        <w:style w:type="paragraph" w:styleId="1"><w:name w:val="heading 1"/><w:basedOn w:val="a"/><w:pPr>\
        <w:spacing w:before="240"/><w:ind w:firstLine="0"/></w:pPr><w:rPr><w:b/><w:sz w:val="32"/></w:rPr></w:style>\
        <w:style w:type="paragraph" w:styleId="x"><w:name w:val="X"/><w:basedOn w:val="y"/></w:style>\
        <w:style w:type="paragraph" w:styleId="y"><w:name w:val="Y"/><w:basedOn w:val="x"/></w:style></w:styles>
        """), theme: nil)
        #expect(styles.css(ofParagraph: nil).text == """
        font-size:11pt;margin-bottom:var(--after,8pt);line-height:var(--line,1.26);text-align:justify;\
        text-indent:35.45pt
        """)
        #expect(styles.css(ofParagraph: "1").text == """
        font-size:16pt;margin-bottom:var(--after,8pt);line-height:var(--line,1.26);text-align:justify;\
        text-indent:0pt;font-weight:bold;margin-top:12pt
        """)
        let layout = styles.layout(ofParagraph: "1"), look = styles.look(ofText: "1")
        #expect(layout.alignment == .justify && layout.firstLine == 0 && layout.before == 12)
        #expect(look.isBold == true && look.size == 16)
        // Two styles that are based on each other.
        #expect(styles.css(ofParagraph: "x")["font-size"] == "11pt")
        #expect(styles.named("heading 1")?.id == "1" && styles.named("heading 1")?.isNew == false)
        #expect(styles.named("heading 2")?.isNew == true)
    }

    @Test func describesTables() throws {
        let styles = WordStyles(try xml("""
        <w:styles><w:style w:type="table" w:styleId="g"><w:name w:val="Table Grid"/><w:pPr>\
        <w:spacing w:after="0" w:line="240" w:lineRule="auto"/></w:pPr><w:tblPr><w:tblBorders>\
        <w:top w:val="single" w:sz="4"/><w:insideH w:val="dotted" w:sz="8" w:color="FF0000"/></w:tblBorders></w:tblPr>\
        <w:tblStylePr w:type="firstRow"><w:rPr><w:b/></w:rPr><w:tcPr><w:shd w:fill="4472C4"/></w:tcPr></w:tblStylePr>\
        <w:tblStylePr w:type="firstCol"><w:rPr><w:b/></w:rPr></w:tblStylePr></w:style></w:styles>
        """), theme: nil)
        let look = styles.look(ofTable: try xml("""
        <w:tblPr><w:tblStyle w:val="g"/><w:tblBorders><w:top w:val="nil"/></w:tblBorders><w:tblLook w:val="0020"/>\
        </w:tblPr>
        """))
        #expect(look.css == """
        --top:none;--inner-h:max(1pt, var(--hair, 0px)) dotted #FF0000;--after:0pt;--line:1.17;--head-weight:bold;\
        --head-fill:#4472C4
        """)
        #expect(look.css(ofCell: try xml("""
        <w:tcPr><w:tcBorders><w:bottom w:val="double" w:sz="4"/></w:tcBorders><w:shd w:fill="EEEEEE"/>\
        <w:vAlign w:val="center"/></w:tcPr>
        """)) == """
        background-color:#EEEEEE;border-bottom:max(2pt, var(--hair, 0px)) double #000000;vertical-align:middle
        """)
    }

    static let bands: [(String, String?)] = [
        ("04A0", "--side-weight:bold;--band-fill:#D9E2F3"), ("0000", "--odd-fill:#D9E2F3"), ("0200", nil),
    ]

    @Test(arguments: bands) func knowsWhichRowsHaveAColor(look: String, css: String?) throws {
        let styles = WordStyles(try xml("""
        <w:styles><w:style w:type="table" w:styleId="g"><w:name w:val="Grid"/>\
        <w:tblStylePr w:type="firstCol"><w:rPr><w:b/></w:rPr></w:tblStylePr>\
        <w:tblStylePr w:type="band1Horz"><w:tcPr><w:shd w:fill="D9E2F3"/></w:tcPr></w:tblStylePr></w:style></w:styles>
        """), theme: nil)
        let table = try xml(#"<w:tblPr><w:tblStyle w:val="g"/><w:tblLook w:val="\#(look)"/></w:tblPr>"#)
        #expect(styles.look(ofTable: table).css == css)
    }

    @Test func knowsThemeFontsAndSymbols() throws {
        let theme = try xml("""
        <a:theme><a:themeElements><a:fontScheme><a:majorFont><a:latin typeface="Aptos Display"/></a:majorFont>\
        <a:minorFont><a:latin typeface=""/></a:minorFont></a:fontScheme></a:themeElements></a:theme>
        """)
        #expect(ThemeFonts(theme) == ThemeFonts(major: "Aptos Display", minor: nil))
        #expect(ThemeFonts.isEastAsian("HY견명조") && ThemeFonts.isEastAsian("Malgun Gothic"))
        #expect(!ThemeFonts.isEastAsian("Century Gothic") && !ThemeFonts.isEastAsian("Times New Roman"))
        #expect(SymbolFonts.letter(try xml(#"<w:sym w:font="Wingdings" w:char="F0FC"/>"#)) == "✓")
        #expect(SymbolFonts.letter(try xml(#"<w:sym w:font="Symbol" w:char="B0"/>"#)) == "°")
        #expect(SymbolFonts.readable("\u{F0B7} a\u{E123}") == "• a•")
    }

    @Test func readsSections() throws {
        let section = WordSection(try xml("""
        <w:sectPr><w:pgSz w:w="16838" w:h="11906" w:orient="landscape"/><w:pgMar w:top="-1000" w:right="1000" \
        w:bottom="1000" w:left="1000" w:gutter="200" w:header="700" w:footer="600"/><w:pgNumType w:start="3"/>\
        <w:titlePg/></w:sectPr>
        """))
        #expect(section.width == 841.9 && section.height == 595.3 && section.top == 50 && section.left == 60)
        #expect(section.header == 35 && section.footer == 30 && section.textWidth == 731.9)
        #expect(section.hasFirstPage && section.firstNumber == 3)
    }

    /// Every kind of mark and attribute goes to the page and back.
    @Test func sendsEverythingBothWays() throws {
        var style = WordTextStyle()
        style.isBold = false
        style.isItalic = true
        style.underline = "wave"
        style.isStruck = true
        style.position = "subscript"
        style.color = "auto"
        style.highlight = "#112233"
        style.size = 10.5
        style.font = "Batang"
        style.link = WordLink("https://example.com/ü", source: 3)
        style.comments = [2, 5]
        style.look = 4
        var layout = WordLayout(style: "a1")
        layout.alignment = .right
        layout.lineHeight = 1.15
        layout.before = 1
        layout.after = 0
        layout.indent = 2.55
        layout.firstLine = -3
        layout.list = ""
        layout.level = 2
        layout.startsPage = false
        let paragraph = WordParagraph(source: 1, layout: layout, inlines: [
            .text("ä 한 я", style), .pause(.column, WordTextStyle()),
            .picture(WordPicture(source: nil, media: "m", width: 1.5, height: 2, description: "d"), style),
            .kept(WordKept(source: 7, kind: .equation, label: "x²"), WordTextStyle()),
        ])
        var sources = WordSources()
        for _ in 0..<4 { _ = sources.add(XMLElement("w:p")) }
        let blocks: [WordBlock] = [
            .paragraph(paragraph), .group(source: 2, blocks: [.kept(WordKept(source: 3, kind: .contents, label: "c"))]),
            .table(WordTable(rows: [WordRow(cells: [
                WordCell(columns: 2, rows: 3, widths: [1.25, 0], blocks: [.paragraph(WordParagraph())]), .gap(2),
            ])])),
        ]
        let nodes = blocks.map { PageNode($0, sources) }
        let data = try JSONEncoder().encode(PageText(blocks: nodes))
        #expect(try WordFile.blocks(fromPage: data) == blocks)
        let same = Data(#"{"blocks":[{"same":3},{"type":"table","content":[{"same":1}]}]}"#.utf8)
        #expect(try WordFile.blocks(fromPage: same) == [
            .same(3), .table(WordTable(rows: [WordRow(source: 1, cells: nil)])),
        ])
    }
}
