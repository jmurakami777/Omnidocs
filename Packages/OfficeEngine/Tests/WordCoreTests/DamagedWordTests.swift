import Foundation
import Testing
@testable import OOXMLCore
@testable import WordCore

/// Numbers at the end of all numbers, and other things that only a damaged file has.
struct DamagedWordTests {
    private static let huge = ["9223372036854775807", "-9223372036854775808", "4294967295", "1e300", "nan", "-inf"]

    @Test(arguments: huge) func readsAndWritesHugeNumbers(_ number: String) throws {
        let file = try TestWord.file("""
        <w:p><w:pPr><w:spacing w:before="\(number)" w:line="\(number)"/><w:ind w:left="\(number)pt"/></w:pPr>\
        <w:r><w:rPr><w:sz w:val="\(number)"/></w:rPr><w:t>Şertnama</w:t></w:r></w:p>\
        <w:tbl><w:tblGrid><w:gridCol w:w="\(number)"/><w:gridCol w:w="100"/></w:tblGrid><w:tr>\
        <w:trPr><w:gridBefore w:val="\(number)"/></w:trPr><w:tc><w:tcPr><w:tcW w:w="\(number)"/>\
        <w:gridSpan w:val="\(number)"/></w:tcPr><w:p><w:r><w:t>가</w:t></w:r></w:p></w:tc></w:tr></w:tbl>\
        <w:p><w:pPr><w:sectPr><w:pgSz w:w="\(number)" w:h="\(number)"/><w:pgNumType w:start="\(number)"/></w:sectPr>\
        </w:pPr></w:p>
        """)
        let new = try TestWord.saved(file) { blocks in
            blocks = blocks.map { block in
                guard case .paragraph(var paragraph) = block, paragraph.text == "Şertnama" else { return block }
                paragraph.inlines.append(.text(" Б", WordTextStyle()))
                return .paragraph(paragraph)
            }
        }
        #expect(try new.paragraph("Şertnama").text == "Şertnama Б")
    }

    @Test func picturesFindAFreeNumber() throws {
        let numbers = Self.huge.prefix(3).map { XMLElement("wp:docPr", ["id": $0]) }
        #expect(FileNumber.next(after: numbers.compactMap { $0.whole("id") }) == 1)
    }
}
