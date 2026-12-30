import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

/// A file that Microsoft Word has written, with nearly everything that people use.
enum TestWord {
    static func url(_ name: String) throws -> URL {
        try #require(Bundle.module.url(forResource: "Files/" + name, withExtension: "docx"))
    }

    static func rich() throws -> WordFile { try WordFile(url("rich")) }

    /// Writes the changes, opens the result again, and hands it over for a look with Word when somebody wants it.
    static func saved(_ file: WordFile, _ edits: WordEdits, sample: String? = nil) throws -> WordFile {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Şertnama.docx")
        try file.write(edits, to: url)
        if let sample, let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            try? FileManager.default.copyItem(
                at: url, to: URL(fileURLWithPath: place).appendingPathComponent("word-\(sample).docx")
            )
        }
        return try WordFile(url)
    }

    static func saved(
        _ file: WordFile, sample: String? = nil, _ change: (inout [WordBlock]) throws -> Void
    ) throws -> WordFile {
        var edits = WordEdits(), blocks = file.body.unchanged
        try change(&blocks)
        edits.body = blocks
        return try saved(file, edits, sample: sample)
    }

    /// A small file with this body.
    static func file(_ body: String, styles: String? = nil) throws -> WordFile {
        var package = WordTemplates.document()
        let start = """
        <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" \
        xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
        """
        let text = start + "<w:body>" + body + "<w:sectPr/></w:body></w:document>"
        package.set(Data(text.utf8), for: PartName("/word/document.xml"))
        if let styles {
            let text = """
            <w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">\(styles)</w:styles>
            """
            package.set(Data(text.utf8), for: PartName("/word/styles.xml"))
        }
        return try WordFile(package)
    }

    /// The XML of the body after a change.
    static func body(_ file: WordFile, _ change: (inout [WordBlock]) throws -> Void) throws -> String {
        var edits = WordEdits(), blocks = file.body.unchanged
        try change(&blocks)
        edits.body = blocks
        let root = try #require(try file.changed(by: edits).xml(of: PartName("/word/document.xml")))
        let text = String(decoding: try #require(root.first("w:body")).data, as: UTF8.self)
        return String(text.split(separator: "\n").last ?? "").replacing("<w:body>", with: "")
            .replacing("<w:sectPr/></w:body>", with: "")
    }
}

extension WordFile {
    /// The paragraph with this text.
    func paragraph(_ text: String) throws -> WordParagraph {
        try #require(body.blocks.flatMap(\.paragraphs).first { $0.text.contains(text) })
    }

    /// The place of the block with this text in the body.
    func index(_ text: String) throws -> Int {
        try #require(body.blocks.firstIndex { $0.paragraphs.contains { $0.text.contains(text) } })
    }
}

extension WordParagraph {
    var text: String {
        inlines.map { inline in
            switch inline {
            case .text(let text, _): text
            case .kept(let kept, _): kept.label
            case .pause, .picture: ""
            }
        }.joined()
    }

    init(_ text: String, style: String? = nil) {
        self.init(layout: WordLayout(style: style), inlines: [.text(text, WordTextStyle())])
    }
}

extension WordBlock {
    /// What people see, without the numbers of the original elements.
    func visible(_ looks: [XMLElement]) -> WordBlock {
        switch self {
        case .paragraph(var paragraph):
            paragraph.source = nil
            let look = paragraph.layout.text?.look.map { looks[$0].hashValue }
            paragraph.layout.text?.look = look
            paragraph.inlines = paragraph.inlines.map { inline in
                var inline = inline
                inline.style.link?.source = nil
                // The same look can have another number.
                inline.style.look = inline.style.look.map { looks[$0].hashValue }
                switch inline {
                case .kept(var kept, let style):
                    kept.source = nil
                    return .kept(kept, style)
                case .picture(var picture, let style):
                    picture.source = nil
                    return .picture(picture, style)
                case .text, .pause: return inline
                }
            }
            return .paragraph(paragraph)
        case .table(let table):
            return .table(WordTable(rows: table.rows.map { row in
                WordRow(cells: row.cells?.map { cell in
                    var cell = cell
                    cell.source = nil
                    cell.blocks = cell.blocks?.map { $0.visible(looks) }
                    return cell
                })
            }))
        case .group(_, let blocks): return .group(source: 0, blocks: blocks.map { $0.visible(looks) })
        case .kept(var kept):
            kept.source = nil
            return .kept(kept)
        case .same: return self
        }
    }
}

extension WordStory {
    var visible: [WordBlock] { blocks.map { $0.visible(sources.looks) } }
}
