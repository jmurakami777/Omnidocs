import Foundation
import PDFCore
@testable import PDFWriting
import Testing

/// What is left in a file beside its pages. After a redaction this matters most.
struct PDFTextsTests {
    private let folder: SampleFolder
    private let changer = PDFChanger(drawing: PlainDrawing())
    private let target: URL

    init() throws {
        folder = try SampleFolder()
        target = folder.url.appendingPathComponent("target.pdf")
    }

    @Test func findsTextsBesideThePages() async throws {
        let texts = try await changer.sideTexts(of: PDFContentsTests.sample("rich"), password: nil)
        for expected in [
            PDFSideText(key: "Title", text: "Sample"), PDFSideText(key: "Author", text: "OmniDocs"),
            PDFSideText(key: "Contents", text: "Проверить"), PDFSideText(key: "Bookmark", text: "부록"),
            PDFSideText(key: "TU", text: "Full name"), PDFSideText(key: "UF", text: "data.csv"),
            PDFSideText(key: "Opt", text: "Turkmenistan"),
        ] {
            #expect(texts.contains(expected), "\(expected)")
        }
        #expect(!texts.contains { ["DA", "CreationDate", "ID"].contains($0.key) })
    }

    @Test func findsThemInAProtectedFile() async throws {
        let password = "Açar 열쇠", file = target
        let plain = try folder.write(Self.secret), passwords = try PDFPasswords(opening: password)
        try await PDFProtector().protect(plain, password: nil, with: passwords, to: file) { _ in }
        let texts = try await changer.sideTexts(of: file, password: password)
        #expect(texts.contains(PDFSideText(key: "Alt", text: "Secret tag")))
        #expect(texts.contains { $0.key == "Metadata" && $0.text.contains("Secret title") })
        await #expect(throws: PDFError.wrongPassword) { try await changer.sideTexts(of: file, password: "no") }
    }

    // MARK: Redaction

    /// The word stands on the first page, in a list that both pages share, and in three more places.
    static let secret = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /StructTreeRoot 6 0 R /Metadata 8 0 R /AcroForm 10 0 R "
            + "/PieceInfo << /App << /Private (Secret copy) >> >> >>",
        "<< /Type /Pages /Kids [3 0 R 9 0 R] /Count 2 /MediaBox [0 0 300 300] "
            + "/Resources << /XObject << /X1 5 0 R /X2 11 0 R >> /Font << /F1 12 0 R >> >> >>",
        "<< /Type /Page /Parent 2 0 R /Contents 4 0 R /Annots [13 0 R] >>",
        SamplePDF.stream("/X1 Do /X2 Do BT /F1 12 Tf 20 200 Td (Secret page) Tj ET"),
        SamplePDF.stream("BT /F1 12 Tf 20 100 Td (Secret form) Tj ET", entries: form),
        "<< /Type /StructTreeRoot /K 7 0 R >>",
        "<< /Type /StructElem /S /P /P 6 0 R /Alt (Secret tag) /Pg 3 0 R >>",
        SamplePDF.stream("<x>Secret title</x>", entries: "/Type /Metadata /Subtype /XML"),
        "<< /Type /Page /Parent 2 0 R /Contents 14 0 R >>",
        "<< /Fields [13 0 R] /XFA (Secret answer) >>",
        SamplePDF.stream("BT /F1 12 Tf 20 50 Td (On both pages) Tj ET", entries: form),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Type /Annot /Subtype /Widget /FT /Tx /T (Secret field) /Rect [20 20 90 40] /P 3 0 R >>",
        SamplePDF.stream("/X2 Do"),
    ])

    private static let form = "/Type /XObject /Subtype /Form /BBox [0 0 300 300] "
        + "/Resources << /Font << /F1 12 0 R >> >>"

    /// Only the first page is covered. The second one stays as it is.
    static func covering(_ file: URL) -> PDFVersion {
        let page = PDFPageID(0), word = PDFWord(text: "Rest", corners: [PDFPoint(x: 40, y: 100)])
        return PDFVersion(
            file: file, changes: PDFChanges(pageCount: 2), images: [page: Data([1])], words: [page: [word]],
            removesDetails: true
        )
    }

    @Test func leavesNothingOfACoveredPage() async throws {
        let file = try folder.write(Self.secret)
        #expect(try await changer.contents(of: file, password: nil).form.fields.map(\.name) == ["Secret field"])
        let losses = try await changer.write(Self.covering(file), to: target) { _ in }
        #expect(losses == [.tags, .xfa])
        let text = try String(decoding: Data(contentsOf: target), as: UTF8.self)
        // The contents are packed, so `check_pdf.sh` looks into them. Here only the names of the parts are visible.
        #expect(!text.contains("Secret") && !text.contains("/X1") && text.contains("/X2"))
        #expect(try await changer.sideTexts(of: target, password: nil).isEmpty)
        #expect(try await changer.contents(of: target, password: nil).form.fields.isEmpty)
    }

    /// All pages share one list, and the form on the second page has the same one. The second page has mistakes, which
    /// readers forgive: a name that nobody knows, and a text that does not end.
    static let shared = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [] /DR 5 0 R >> >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 300] /Resources 5 0 R >>",
        "<< /Type /Page /Parent 2 0 R /Contents 6 0 R >>",
        "<< /Type /Page /Parent 2 0 R /Contents 7 0 R /Annots [13 0 R] >>",
        "<< /XObject << /X1 8 0 R /X2 9 0 R /X3 14 0 R >> /Pattern << /P1 10 0 R /P#32 11 0 R >> "
            + "/Properties << /M1 << /Note (Secret note) >> >> /Font << /F1 12 0 R >> >>",
        SamplePDF.stream("/X1 Do /Span /M1 BDC EMC /Pattern cs /P1 scn 0 0 300 300 re f"),
        SamplePDF.stream("/X2 Do /Unknown Do /Pattern cs /P2 scn 0 0 9 9 re f BT /F1 12 Tf (On both pages) Tj ET (a"),
        SamplePDF.stream("BT /F1 12 Tf 20 100 Td (Secret form) Tj ET", entries: form),
        // Its list is that of the pages.
        SamplePDF.stream(
            "BT /F1 12 Tf 20 50 Td (In a form) Tj ET /X3 Do",
            entries: "/Type /XObject /Subtype /Form /BBox [0 0 300 300] /Resources 5 0 R"
        ),
        SamplePDF.stream("% Secret pattern", entries: pattern),
        SamplePDF.stream("% Kept pattern", entries: pattern),
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Type /Annot /Subtype /Stamp /Rect [20 20 90 40] /AP << /N 9 0 R >> >>",
        SamplePDF.stream("0 0 5 5 re f", entries: "/Type /XObject /Subtype /Form /BBox [0 0 300 300]"),
    ])

    private static let pattern = "/Type /Pattern /PatternType 1 /PaintType 1 /TilingType 1 /BBox [0 0 9 9] /XStep 9 "
        + "/YStep 9 /Resources << >>"

    /// No matter whether the first page is blacked out, deleted, or left behind in another file.
    @Test func leavesNothingInASharedList() async throws {
        let file = try folder.write(Self.shared), plain = try folder.write(SamplePDF.data, to: "one.pdf")
        let source = PDFSourceID(), added = PDFVersion.AddedFile(url: file, title: "Shared")
        let merged = PDFChanges(pageCount: 1).inserting([.file(source, page: 1)], at: 1)
        let versions = [
            Self.covering(file), PDFVersion(file: file, changes: PDFChanges(pageCount: 2).deleting([PDFPageID(0)])),
            PDFVersion(file: plain, changes: merged, files: [source: added]),
        ]
        for (index, version) in versions.enumerated() {
            let result = folder.url.appendingPathComponent("shared\(index).pdf")
            _ = try await changer.write(version, to: result) { _ in }
            let text = try String(decoding: Data(contentsOf: result), as: UTF8.self)
            for name in ["/X1", "/P1", "/M1", "Secret"] { #expect(!text.contains(name), "\(name) in \(index)") }
            for name in ["/X2", "/X3", "/P2", "/F1"] { #expect(text.contains(name), "\(name) in \(index)") }
        }
    }

    @Test func keepsTheDetailsUnlessTheyShallGo() async throws {
        let version = try PDFVersion(file: PDFContentsTests.sample("rich"), changes: PDFChanges(pageCount: 3))
        _ = try await changer.write(version, to: target) { _ in }
        #expect(try await changer.sideTexts(of: target, password: nil).contains { $0.text == "Sample" })
    }
}
