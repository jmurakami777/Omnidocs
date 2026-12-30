#if canImport(UIKit)
import Foundation
import PDFCore
import PDFEngine
import PDFKit
import PDFWriting
import Testing
import UIKit

/// The whole way: changes, the pictures for them, the new file, and what iOS finds in it.
struct PDFSavingTests {
    private static let names = "Öwezow Žeňiş, Иванова, 김민수"

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let changer = PDFChanger(drawing: PDFLookPainter())
    private let rich: URL

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        rich = try #require(Bundle.module.url(forResource: "rich", withExtension: "pdf", subdirectory: "Samples"))
    }

    private func write(_ version: PDFVersion, named name: String) async throws -> PDFDocument {
        let file = folder.appendingPathComponent("\(name).pdf")
        _ = try await changer.write(version, to: file) { _ in }
        if let results = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            let copy = URL(fileURLWithPath: results).appendingPathComponent("saved-\(name).pdf")
            try? FileManager.default.removeItem(at: copy)
            try FileManager.default.copyItem(at: file, to: copy)
        }
        return try #require(PDFDocument(url: file))
    }

    /// The page as a picture, one point for each unit. It is also published, so that somebody can look at it.
    private func picture(of document: PDFDocument, page: Int = 0, named name: String) throws -> Picture {
        let page = try #require(document.page(at: page))
        let picture = try Picture(page)
        if let results = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            let large = page.thumbnail(of: CGSize(width: 1190, height: 1684), for: .cropBox)
            try large.pngData()?.write(to: URL(fileURLWithPath: results).appendingPathComponent("saved-\(name).png"))
        }
        return picture
    }

    // MARK: Pictures

    @Test func everyPictureHasAPageOfItsSize() throws {
        let area = PDFArea(x: 100, y: 200, width: 220, height: 40)
        let mark = PDFMark(page: PDFPageID(0), content: .text(Self.names, size: 14), area: area, color: .blue)
        let line = PDFMark(
            page: PDFPageID(0), content: .line(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 1, y: 1), hasArrow: true),
            area: area, color: .red, lineWidth: 2
        )
        let looks = [PDFLook.mark(mark), .mark(line)]
        let document = try #require(PDFDocument(data: PDFLookPainter().pages(with: looks)))
        #expect(document.pageCount == 2)
        for (index, look) in looks.enumerated() {
            let box = try #require(document.page(at: index)).bounds(for: .mediaBox)
            #expect(abs(box.width - look.area.width) < 0.01 && abs(box.height - look.area.height) < 0.01)
            #expect(box.origin == .zero)
        }
        let text = try #require(document.page(at: 0)?.string)
        for word in Self.names.split(separator: " ") { #expect(text.composed.contains(String(word).composed)) }
    }

    @Test func measuresTexts() {
        let line = PDFTextMeasure.size(of: "Açar", size: 20, width: .infinity)
        let twoLines = PDFTextMeasure.size(of: "Açar\nAçar", size: 20, width: .infinity)
        #expect((35...60).contains(line.width) && (18...30).contains(line.height))
        #expect(twoLines.width == line.width && twoLines.height > 1.7 * line.height)
        #expect(PDFTextMeasure.size(of: "Açar Açar", size: 20, width: line.width).height == twoLines.height)
    }

    // MARK: Marks

    private static let marks: [PDFMark] = {
        let page = PDFPageID(0), blue = PDFColor.blue, red = PDFColor.red
        func mark(
            _ content: PDFMark.Content, _ x: Double, _ y: Double, _ width: Double, _ height: Double, _ color: PDFColor,
            _ lineWidth: Double = 4
        ) -> PDFMark {
            PDFMark(
                page: page, content: content, area: PDFArea(x: x, y: y, width: width, height: height), color: color,
                lineWidth: lineWidth
            )
        }
        let line = PDFArea(x: 72, y: 717, width: 230, height: 13)
        let zigzag = [PDFPoint(x: 0.05, y: 0.1), PDFPoint(x: 0.5, y: 0.9), PDFPoint(x: 0.95, y: 0.1)]
        return [
            mark(.highlight([line]), line.x, line.y, line.width, line.height, .yellow),
            mark(.underline([line]), line.x, line.y, line.width, line.height, .green),
            mark(.strikeout([line]), line.x, line.y, line.width, line.height, red),
            mark(.note("Bellik"), 540, 780, 24, 24, .yellow), mark(.text(names, size: 14), 330, 690, 220, 18, blue),
            mark(.rectangle, 330, 600, 100, 60, red), mark(.ellipse, 450, 600, 100, 60, blue),
            mark(
                .line(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 1, y: 1), hasArrow: true), 330, 500, 100, 60, red
            ),
            mark(.drawing([PDFStroke(points: zigzag, width: 0.04)]), 450, 500, 100, 60, blue),
            mark(.stamp("APPROVED"), 330, 430, 120, 34, red),
        ]
    }()

    @Test func marksLookTheSameInTheFile() async throws {
        let changes = Self.marks.reduce(PDFChanges(pageCount: 3)) { $0.setting($1) }
        let document = try await write(PDFVersion(file: rich, changes: changes), named: "marks")
        let page = try #require(document.page(at: 0))
        let old = try #require(PDFDocument(url: rich)?.page(at: 0)?.annotations.count)
        #expect(page.annotations.count == old + Self.marks.count)

        let picture = try picture(of: document, named: "marks")
        #expect(picture.color(x: 331.5, y: 630).isRed && picture.color(x: 380, y: 630).isWhite)
        #expect(picture.color(x: 451.5, y: 630).isBlue && picture.color(x: 500, y: 630).isWhite)
        #expect(picture.color(x: 380, y: 530).isRed)
        // The paper gets the colour of the highlighter, the letters stay dark.
        let line = PDFArea(x: 74, y: 724, width: 220, height: 6)
        #expect(picture.colors(in: line).contains { $0.isYellow } && picture.colors(in: line).contains { $0.isDark })
        #expect(picture.colors(in: PDFArea(x: 335, y: 435, width: 110, height: 24)).contains { $0.isRed })

        // On the screen they are drawn by the same code, before they are saved.
        let shown = try #require(PDFDocument(url: rich)), screen = try #require(shown.page(at: 0))
        for mark in Self.marks { screen.addAnnotation(PDFMarkAnnotation(mark)) }
        let before = try self.picture(of: shown, named: "marks-screen")
        #expect(before.difference(from: picture) < 0.01)
    }

    /// PDFKit puts the pictures of new marks over the page, where a colour cannot be mixed with the letters below.
    @Test func wordsShineThroughANewHighlight() throws {
        let area = PDFArea(x: 0, y: 0, width: 20, height: 20)
        let mark = PDFMark(page: PDFPageID(0), content: .highlight([area]), area: area, color: .yellow, lineWidth: 1)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let layer = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 20), format: format).image {
            mark.draw(in: $0.cgContext)
        }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1), format: format).pngData {
            UIColor.black.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
            layer.draw(at: .zero)
        }
        let pixel = try #require(UIImage(data: picture)?.cgImage?.dataProvider?.data as Data?)
        #expect(pixel.prefix(3).allSatisfy { $0 < 150 })
    }

    @Test func everythingBecomesAPartOfThePage() async throws {
        let changes = Self.marks.reduce(PDFChanges(pageCount: 3)) { $0.setting($1) }
        let version = PDFVersion(file: rich, changes: changes, flattening: .everything)
        let document = try await write(version, named: "marks-flat")
        #expect(document.page(at: 0)?.annotations.isEmpty == true)
        #expect(document.page(at: 0)?.string?.composed.contains("김민수".composed) == true)
        #expect(try picture(of: document, named: "marks-flat").color(x: 331.5, y: 630).isRed)
    }

    // MARK: Forms

    @Test(arguments: [PDFVersion.Flattening.nothing, .fields])
    func answersStandOnThePage(flattening: PDFVersion.Flattening) async throws {
        let changes = PDFChanges(pageCount: 3).setting(.text(Self.names), for: "name")
            .setting(.choice("Yes"), for: "agree").setting(.choice("large"), for: "size")
            .setting(.choice("Korea"), for: "country").setting(.choice("t"), for: "topics")
            .setting(.text("30.12.2026"), for: "date")
        let name = flattening == .nothing ? "form" : "form-flat"
        let document = try await write(
            PDFVersion(file: rich, changes: changes, flattening: flattening), named: name
        )
        let page = try #require(document.page(at: 0)), picture = try picture(of: document, named: name)
        for area in [
            PDFArea(x: 76, y: 643, width: 100, height: 16), PDFArea(x: 75, y: 603, width: 10, height: 10),
            PDFArea(x: 115, y: 563, width: 10, height: 10), PDFArea(x: 76, y: 523, width: 60, height: 16),
            PDFArea(x: 76, y: 423, width: 60, height: 16),
        ] {
            #expect(picture.colors(in: area).contains { $0.isDark }, "\(area)")
        }
        #expect(picture.colors(in: PDFArea(x: 75, y: 563, width: 10, height: 10)).allSatisfy { !$0.isDark })

        if flattening == .nothing {
            let fields = page.annotations.filter { $0.fieldName == "name" }
            #expect(fields.map { $0.widgetStringValue?.composed } == [Self.names.composed])
        } else {
            let text = try #require(page.string).composed
            for word in ["Öwezow", "Иванова", "김민수", "Korea", "30.12.2026"] {
                #expect(text.contains(word.composed), "\(word)")
            }
        }
    }

    // MARK: Pictures with text

    @Test func wordsOverAPictureCanBeFoundButNotSeen() async throws {
        let paper = UIGraphicsImageRenderer(size: CGSize(width: 595, height: 842)).jpegData(withCompressionQuality: 1) {
            UIColor.white.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 595, height: 842))
        }
        let word = PDFWord(text: "Şertnama", corners: [
            PDFPoint(x: 100, y: 500), PDFPoint(x: 200, y: 500), PDFPoint(x: 200, y: 520), PDFPoint(x: 100, y: 520),
        ])
        let page = PDFPageID(0)
        let version = PDFVersion(
            file: rich, changes: PDFChanges(pageCount: 3), images: [page: paper], words: [page: [word]]
        )
        let document = try await write(version, named: "scan")
        let text = try #require(document.page(at: 0)?.string)
        #expect(text.composed.contains("Şertnama".composed) && !text.contains("First page"))
        let picture = try picture(of: document, named: "scan")
        #expect(!picture.colors(in: PDFArea(x: 0, y: 0, width: 595, height: 842)).contains { !$0.isWhite })

        let found = try #require(document.findString("Şertnama", withOptions: .caseInsensitive).first)
        let place = found.bounds(for: try #require(document.page(at: 0)))
        #expect(place.insetBy(dx: -4, dy: -6).contains(CGRect(x: 100, y: 500, width: 100, height: 20)))
    }

    // MARK: Redaction

    /// A page that is turned and does not begin at 0, 0.
    private func secret() throws -> URL {
        func stream(_ text: String) -> String { "<< /Length \(text.utf8.count) >>\nstream\n\(text)\nendstream" }
        let objects = [
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 /MediaBox [100 50 700 450] /Rotate 90 "
                + "/Resources << /Font << /F1 5 0 R >> >> >>",
            "<< /Type /Page /Parent 2 0 R /Contents 4 0 R >>",
            stream("BT /F1 20 Tf 0 1 -1 0 200 100 Tm (Public words) Tj 0 -40 Td (Secret 12345 name) Tj ET"),
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        ]
        var file = "%PDF-1.4\n", places = ""
        for (index, object) in objects.enumerated() {
            places += String(format: "%010d 00000 n \n", file.utf8.count)
            file += "\(index + 1) 0 obj\n\(object)\nendobj\n"
        }
        file += "xref\n0 6\n0000000000 65535 f \n\(places)trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n"
            + "\(file.utf8.count)\n%%EOF\n"
        let url = folder.appendingPathComponent("secret.pdf")
        try Data(file.utf8).write(to: url)
        return url
    }

    @Test func coveredWordsAreGone() async throws {
        let file = try secret(), old = try #require(PDFDocument(url: file)?.page(at: 0))
        let range = ((old.string ?? "") as NSString).range(of: "12345")
        let place = PDFArea(try #require(old.selection(for: range)).bounds(for: old))
        let opened = try await PDFKitTools(protector: PDFProtector()).open(file, password: nil)
        #expect(await opened.text(of: 0).contains("12345"))
        let covered = try await opened.covering([place.grown(by: 1)], on: 0), page = PDFPageID(0)
        #expect(covered.covered == ["12345"] && covered.words.map(\.text) == ["Public", "words", "Secret", "name"])

        let version = PDFVersion(
            file: file, changes: PDFChanges(pageCount: 1), images: [page: covered.image], words: [page: covered.words]
        )
        let document = try await write(version, named: "redacted"), new = try #require(document.page(at: 0))
        let text = try #require(new.string)
        for word in ["Public", "words", "Secret", "name"] { #expect(text.contains(word), "\(word)") }
        #expect(!text.contains("12345") && new.rotation == 90 && new.bounds(for: .cropBox).minX == 100)

        // The picture looks as before, except for the black area.
        let before = try Picture(old), after = try picture(of: document, named: "redacted")
        let expected = before.difference(from: after)
        #expect(expected > 0.001 && expected < 0.03, "\(expected)")
        let found = try #require(document.findString("Public", withOptions: []).first).bounds(for: new)
        #expect(PDFArea(found).grown(by: 6).contains(PDFPoint(x: 190, y: 130)), "\(found)")
    }

    /// In the simulator this needs some seconds.
    @Test func recognizesTextInAPicture() async throws {
        let tools = PDFKitTools(protector: PDFProtector())
        for language in ["ru-RU", "ko-KR", "en-US"] { #expect(tools.recognitionLanguages.contains(language)) }
        // To the right of the form fields nothing stands on this page.
        let words = [("Agreement", 640.0), ("between", 600), ("ministries", 560)].map { text, y in
            PDFMark(
                page: PDFPageID(0), content: .text(text, size: 28), area: PDFArea(x: 330, y: y, width: 230, height: 34),
                color: .black
            )
        }
        let changes = words.reduce(PDFChanges(pageCount: 3)) { $0.setting($1) }
        let shown = try await write(PDFVersion(file: rich, changes: changes), named: "text")
        let paper = try #require(shown.page(at: 0)).thumbnail(of: CGSize(width: 1190, height: 1684), for: .cropBox)
        let page = PDFPageID(0), image = try #require(paper.jpegData(compressionQuality: 0.9))
        let photoOnly = PDFVersion(file: rich, changes: PDFChanges(pageCount: 3), images: [page: image])
        _ = try await write(photoOnly, named: "photo")
        let photo = try await tools.open(folder.appendingPathComponent("photo.pdf"), password: nil)
        #expect(await photo.text(of: 0).isEmpty)
        let found = try await photo.recognizedWords(on: 0, languages: ["en-US"])
        let word = try #require(found.first { $0.text == "Agreement" }, "\(found.map(\.text))")
        #expect(PDFArea(x: 320, y: 630, width: 200, height: 50).contains(word.corners[0]), "\(word.corners)")
    }

    // MARK: Passwords

    @Test func opensPasswordsOfAllForms() async throws {
        let protector = PDFProtector(), tools = PDFKitTools(protector: PDFProtector()), password = "Açar 열쇠"
        let one = folder.appendingPathComponent("one.pdf"), two = folder.appendingPathComponent("two.pdf")
        try await protector.protect(rich, password: nil, with: PDFPasswords(opening: password), to: one) { _ in }
        // PDFKit itself, as every app of Apple uses it.
        let document = try #require(PDFDocument(url: one))
        #expect(document.isLocked && document.unlock(withPassword: password))
        #expect(document.permissionsStatus == .owner)

        let passwords = try PDFPasswords(opening: password, changing: "ключ", permissions: .printing)
        try await protector.protect(rich, password: nil, with: passwords, to: two) { _ in }
        let file = try await tools.open(two, password: password), info = await file.info()
        #expect(info.pageCount == 3 && info.permissions == .printing)
        #expect(try await tools.open(two, password: "ключ").info().permissions == .all)
        await #expect(throws: PDFError.wrongPassword) { try await tools.open(two, password: "Acar") }
        await #expect(throws: PDFError.passwordRequired) { try await tools.open(two, password: nil) }
    }
}

extension String {
    fileprivate var composed: String { precomposedStringWithCanonicalMapping }
}
#endif
