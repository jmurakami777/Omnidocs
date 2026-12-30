#if DEBUG
import Foundation
import WordCore

/// An invented report for the UI tests, with everything that the Word screen can show.
enum DemoWord {
    static func write(to url: URL) throws {
        let file = try WordFile()
        func style(_ level: Int) -> String? { file.paragraphStyles.first { $0.heading == level }?.id }
        var edits = WordEdits()
        edits.body = [
            paragraph("1-nji bölüm. Şertnama", style: style(1)),
            .paragraph(WordParagraph(inlines: [
                .text("This is an invented report. It only shows how a text looks. ", WordTextStyle()),
                .text("Türkmençe mysal: ä, ç, ž, ň, ö, ş, ü, ý.", changed { $0.isBold = true }),
                .text(" Пример текста: ёж, подъезд, щётка. ", changed { $0.color = "C00000" }),
                .text("예시 문서입니다.", changed { ($0.highlight, $0.comments) = ("yellow", [1]) }),
            ])),
            paragraph("Глава 2. Пример текста", style: style(2)),
            paragraph("The first point", list: "number-1"),
            paragraph("The second point", list: "number-1"),
            paragraph("A detail", list: "bullet-1"),
            .table(table),
            paragraph("제3장. 예시", style: style(2)),
        ]
        edits.body? += (1...30).map { paragraph("\($0). The date of the meeting is not fixed yet.") }
        edits.comments = [WordComment(id: 1, author: "A. Reader", date: .now, text: "Please check this sentence.")]
        try file.write(edits, to: url)
    }

    private static var table: WordTable {
        WordTable(rows: [["Item", "Amount"], ["Paper", "120"], ["Travel", "800"]].map { words in
            WordRow(cells: words.map { WordCell(widths: [200], blocks: [paragraph($0)]) })
        })
    }

    private static func paragraph(_ text: String, style: String? = nil, list: String? = nil) -> WordBlock {
        var layout = WordLayout(style: style)
        layout.list = list
        return .paragraph(WordParagraph(layout: layout, inlines: [.text(text, WordTextStyle())]))
    }

    private static func changed(_ change: (inout WordTextStyle) -> Void) -> WordTextStyle {
        var style = WordTextStyle()
        change(&style)
        return style
    }
}
#endif
