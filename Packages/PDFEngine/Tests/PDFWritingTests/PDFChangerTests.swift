import Foundation
import PDFCore
@testable import PDFWriting
import Testing

/// Every test changes `rich.pdf`, reads the new file and looks for what must still be there.
struct PDFChangerTests {
    private let folder: SampleFolder
    private let changer = PDFChanger(drawing: PlainDrawing())
    private let source: URL
    private let target: URL

    init() throws {
        folder = try SampleFolder()
        source = try PDFContentsTests.sample("rich")
        target = folder.url.appendingPathComponent("target.pdf")
    }

    /// The contents of the new file.
    private func write(
        _ changes: PDFChanges, file: URL? = nil, password: String? = nil,
        flattening: PDFVersion.Flattening = .nothing, images: [PDFPageID: Data] = [:],
        words: [PDFPageID: [PDFWord]] = [:]
    ) async throws -> PDFContents {
        let version = PDFVersion(
            file: file ?? source, password: password, changes: changes, flattening: flattening, images: images,
            words: words
        )
        _ = try await changer.write(version, to: target) { _ in }
        return try await changer.contents(of: target, password: password)
    }

    private func raw(_ file: URL? = nil) throws -> String {
        try String(decoding: Data(contentsOf: file ?? target), as: UTF8.self)
    }

    private static let page = PDFPageID(0)
    private static let red = PDFColor(red: 1, green: 0, blue: 0, opacity: 0.5)

    /// One mark of every kind.
    private static let marks: [PDFMark] = {
        let line = PDFArea(x: 72, y: 700, width: 200, height: 14)
        let box = PDFArea(x: 300, y: 300, width: 80, height: 40)
        let contents: [(PDFMark.Content, PDFArea)] = [
            (.highlight([line, line.moved(x: 0, y: -20)]), line.united(with: line.moved(x: 0, y: -20))),
            (.underline([line]), line), (.strikeout([line]), line),
            (.note("Bellik: seret! 메모 (1)"), PDFArea(x: 20, y: 700, width: 20, height: 20)),
            (.text("Düşündiriş", size: 14), box), (.rectangle, box), (.ellipse, box),
            (.line(from: PDFPoint(x: 0, y: 0), to: PDFPoint(x: 1, y: 1), hasArrow: true), box),
            (.line(from: PDFPoint(x: 0, y: 1), to: PDFPoint(x: 1, y: 0), hasArrow: false), box),
            (.drawing([PDFStroke(points: [PDFPoint(x: 0, y: 0), PDFPoint(x: 0.5, y: 1)], width: 0.05)]), box),
            (.stamp("DRAFT"), box),
        ]
        return contents.map { PDFMark(page: page, content: $0, area: $1, color: red, lineWidth: 4, turn: 90) }
    }()

    // MARK: Marks

    @Test func writesEveryKindOfMark() async throws {
        let changes = Self.marks.reduce(PDFChanges(pageCount: 3)) { $0.setting($1) }
        let new = try await write(changes)
        let found = new.marks.filter { $0.page == Self.page }
        #expect(found.map(\.content) == Self.marks.map(\.content))
        #expect(found.map(\.area) == Self.marks.map(\.area))
        for mark in found {
            #expect(mark.color == Self.red && mark.hasLook)
            #expect(mark.turn == (Self.hasDirection(mark) ? 90 : 0))
        }
        #expect(new.form.fields.count == 7 && new.attachmentCount == 1)
        // The other page is untouched.
        #expect(new.marks.count == Self.marks.count + 1)
    }

    private static func hasDirection(_ mark: PDFMark) -> Bool {
        switch mark.content {
        case .highlight, .underline, .strikeout, .text, .stamp: true
        default: false
        }
    }

    @Test func changesAMarkOfAnotherApp() async throws {
        let old = try #require(try await changer.contents(of: source, password: nil).marks.first)
        let blue = PDFColor(red: 0, green: 0, blue: 1, opacity: 1)
        let new = try await write(PDFChanges(pageCount: 3).setting(old.with(color: blue)))
        #expect(new.marks.count == 1)
        // It keeps its author, and it lies on top now.
        #expect(new.marks.first?.color == blue.with(opacity: old.color.opacity))
        #expect(new.marks.first?.content == old.content)
        #expect(new.marks.first?.origin == PDFMark.Origin(page: PDFPageID(1), index: 3))
        #expect(try raw().contains("(Reviewer)"))
    }

    /// A note with a window, an answer to it with a window of its own, and an answer to the answer.
    private static let discussion = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Annots [8 0 R 7 0 R 6 0 R 5 0 R 4 0 R 9 0 R] >>",
        "<< /Type /Annot /Subtype /Text /Rect [10 10 30 30] /Contents (Question) /Popup 5 0 R >>",
        "<< /Type /Annot /Subtype /Popup /Rect [40 10 90 30] /Parent 4 0 R >>",
        "<< /Type /Annot /Subtype /Text /Rect [10 10 30 30] /Contents (Answer) /IRT 4 0 R /Popup 7 0 R >>",
        "<< /Type /Annot /Subtype /Popup /Rect [40 10 90 30] >>",
        "<< /Type /Annot /Subtype /Text /Rect [10 10 30 30] /Contents (Thanks) /IRT 6 0 R >>",
        "<< /Type /Annot /Subtype /Text /Rect [10 50 30 70] /Contents (Other) >>",
    ])

    @Test func deletesAMarkWithItsWindowAndAnswers() async throws {
        let file = try folder.write(Self.discussion)
        let old = try await changer.contents(of: file, password: nil)
        #expect(old.marks.map(\.content) == [.note("Question"), .note("Other")])
        let new = try await write(PDFChanges(pageCount: 1).deleting(old.marks[0]), file: file)
        #expect(new.marks.map(\.content) == [.note("Other")])
        let text = try raw()
        for word in ["/Popup", "Question", "Answer", "Thanks"] { #expect(!text.contains(word)) }
    }

    // MARK: Form

    private static let values: [String: PDFFieldValue] = [
        "name": .text("김민수 Öwezow"), "agree": .choice("Yes"), "size": .choice("large"), "country": .choice("Korea"),
        "topics": .choice("t"), "date": .text("31.12.2026"),
    ]

    private static let filled = values.reduce(PDFChanges(pageCount: 3)) { $0.setting($1.value, for: $1.key) }

    @Test func fillsInAForm() async throws {
        let new = try await write(Self.filled)
        for (name, value) in Self.values {
            #expect(new.form.fields.first { $0.name == name }?.value == value, "\(name)")
        }
        #expect(new.marks.count == 1 && new.form.fields.count == 7)
        #expect(new.form.fields.first { $0.name == "size" }?.places.map(\.hasLook) == [true, true])

        // And back again.
        let empty = Self.values.keys.reduce(PDFChanges(pageCount: 3)) { changes, name in
            changes.setting(["name", "date"].contains(name) ? .text("") : .choice(nil), for: name)
        }
        let second = folder.url.appendingPathComponent("second.pdf")
        _ = try await changer.write(PDFVersion(file: target, changes: empty), to: second) { _ in }
        let last = try await changer.contents(of: second, password: nil)
        #expect(last.form.fields.allSatisfy { $0.value.isEmpty })
    }

    /// One field on each page. The user may answer the first one in other words than those of the list.
    private static let twoFields = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [5 0 R 6 0 R] /DA (/Helv 12 Tf 0 g) >> >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 300] >>",
        "<< /Type /Page /Parent 2 0 R /Annots [5 0 R] >>",
        "<< /Type /Page /Parent 2 0 R /Annots [6 0 R] >>",
        "<< /Type /Annot /Subtype /Widget /FT /Ch /Ff 393216 /Opt [(Ashgabat) (Seoul)] /T (city) "
            + "/Rect [20 20 90 40] /P 3 0 R >>",
        "<< /Type /Annot /Subtype /Widget /FT /Tx /T (note) /Rect [20 20 90 40] /P 4 0 R >>",
    ])

    @Test func takesAnAnswerThatIsNotInTheList() async throws {
        let file = try folder.write(Self.twoFields)
        let new = try await write(PDFChanges(pageCount: 2).setting(.text("Mary"), for: "city"), file: file)
        #expect(new.form.fields.first { $0.name == "city" }?.value.text == "Mary")
    }

    @Test func anAnswerGoesWithItsPage() async throws {
        let file = try folder.write(Self.twoFields)
        let filled = PDFChanges(pageCount: 2).setting(.text("a"), for: "note").setting(.choice("Seoul"), for: "city")
        let new = try await write(filled.deleting([PDFPageID(1)]), file: file)
        #expect(new.form.fields.map(\.name) == ["city"] && new.form.fields.first?.value.text == "Seoul")
    }

    @Test func makesAFormAPartOfThePage() async throws {
        let new = try await write(Self.filled, flattening: .fields)
        #expect(new.form.fields.isEmpty && new.marks.count == 1)
        let text = try raw()
        #expect(!text.contains("/AcroForm") && !text.contains("/Widget"), "\(Self.around("/Widget", in: text))")
        #expect(text.components(separatedBy: "/Subtype /Link").count == 3)

        try FileManager.default.removeItem(at: target)
        #expect(try await write(Self.filled, flattening: .everything).marks.isEmpty)
        #expect(try raw().components(separatedBy: "/Subtype /Link").count == 3)
    }

    private static func around(_ word: String, in text: String) -> String {
        guard let place = text.range(of: word) else { return "" }
        return String(text[..<place.lowerBound].suffix(300) + text[place.lowerBound...].prefix(300))
    }

    // MARK: Pages

    @Test func turnsAndCropsPages() async throws {
        let area = PDFArea(x: 50, y: 60, width: 300, height: 400)
        let changes = PDFChanges(pageCount: 3).rotating([PDFPageID(0), PDFPageID(2)], by: 270)
            .cropping(PDFPageID(1), to: area)
        let new = try await write(changes)
        #expect(new.pages.map(\.turn) == [270, 0, 0])
        #expect(new.pages[1].area == area)
    }

    @Test func leavesOnlyThePictureOfAPage() async throws {
        let new = try await write(
            PDFChanges(pageCount: 3), images: [Self.page: Data([1])],
            words: [Self.page: [PDFWord(text: "visible", corners: [PDFPoint(x: 72, y: 700)])]]
        )
        #expect(new.pages.count == 3 && new.pages[0].area == PDFArea(x: 0, y: 0, width: 595, height: 842))
        // All fields were on this page.
        #expect(new.form.fields.isEmpty && new.marks.count == 1)
        #expect(try !raw().contains("Full name"))
    }

    // MARK: Safety

    @Test func keepsProtectionAndRights() async throws {
        let locked = folder.url.appendingPathComponent("locked.pdf")
        let passwords = try PDFPasswords(opening: "Açar 열쇠", changing: "ключ", permissions: .printing)
        try await PDFProtector().protect(source, password: nil, with: passwords, to: locked) { _ in }
        // Whoever has only the first password can use it, and the rights stay as they are.
        let new = try await write(Self.filled, file: locked, password: "Açar 열쇠")
        #expect(new.form.fields.first?.value == Self.values["name"])
        let protection = try await PDFProtector().protection(of: target, password: "Açar 열쇠")
        #expect(protection == PDFProtection(cipher: .aes256, permissions: .printing, isOwner: false))
        await #expect(throws: PDFError.passwordRequired) { try await changer.contents(of: target, password: nil) }
    }

    @Test func takesSignaturesOff() async throws {
        let signed = try folder.write(Self.signed, to: "signed.pdf")
        #expect(try await changer.contents(of: signed, password: nil).isSigned)
        let version = PDFVersion(file: signed, changes: PDFChanges(pageCount: 1))
        let losses = try await changer.write(version, to: target) { _ in }
        #expect(losses == [.signatures])
        let new = try await changer.contents(of: target, password: nil)
        #expect(!new.isSigned && new.form.fields.map(\.name) == ["person.note"])
        #expect(new.marks.map(\.content) == [.other("Stamp")])
        #expect(try !raw().contains("adbe.pkcs7") && !raw().contains("/SigFlags"))
    }

    /// Two signatures below one parent, of which one has nothing but a place.
    private static let signed = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [4 0 R] /SigFlags 3 >> >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Annots [5 0 R 7 0 R] >>",
        "<< /T (person) /Kids [5 0 R 7 0 R] >>",
        "<< /Type /Annot /Subtype /Widget /FT /Sig /T (sign) /Parent 4 0 R /V 6 0 R /Rect [10 10 90 40] /F 132 "
            + "/P 3 0 R /AP << /N 8 0 R >> >>",
        "<< /Type /Sig /Filter /Adobe.PPKLite /SubFilter /adbe.pkcs7.detached /Contents <00> /ByteRange [0 1 2 3] >>",
        "<< /Type /Annot /Subtype /Widget /FT /Tx /T (note) /Parent 4 0 R /Rect [10 50 90 70] /P 3 0 R >>",
        SamplePDF.stream("0 0 80 30 re S", entries: "/Type /XObject /Subtype /Form /BBox [0 0 80 30]"),
    ])

    @Test func refusesARecipeThatDoesNotFit() throws {
        let empty = PDFValue.dictionary([:]), wrong = PDFValue.dictionary(["Drop": .array([.integer(99)])])
        for recipe in [
            PDFValue.integer(1), empty, .dictionary(["Pages": .array([empty])]),
            .dictionary(["Pages": .array([wrong, empty, empty])]),
        ] {
            #expect(throws: PDFError.damaged) {
                try PDFChanger.change(source, "", recipe: recipe, pictures: Data(), to: target) { _ in }
            }
            #expect(!FileManager.default.fileExists(atPath: target.path))
        }
    }

    @Test func leavesNothingBehindWhenItIsStopped() async throws {
        let (changer, source, target) = (changer, source, target)
        let task = Task {
            try await changer.write(PDFVersion(file: source, changes: Self.filled), to: target) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}
