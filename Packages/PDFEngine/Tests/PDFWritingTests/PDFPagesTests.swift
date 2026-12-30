import Foundation
import PDFCore
@testable import PDFWriting
import Testing

/// Moving, deleting and adding pages. What depends on them has to follow.
struct PDFPagesTests {
    private let folder: SampleFolder
    private let changer = PDFChanger(drawing: PlainDrawing())
    private let rich: URL
    private let target: URL

    init() throws {
        folder = try SampleFolder()
        rich = try PDFContentsTests.sample("rich")
        target = folder.url.appendingPathComponent("target.pdf")
    }

    private func write(_ version: PDFVersion) async throws -> (PDFContents, Set<PDFLoss>, text: String) {
        try? FileManager.default.removeItem(at: target)
        let losses = try await changer.write(version, to: target) { _ in }
        let text = try String(decoding: Data(contentsOf: target), as: UTF8.self)
        return (try await changer.contents(of: target, password: nil), losses, text)
    }

    /// As qpdf writes it.
    private func hex(_ title: String) -> String {
        "<feff" + title.utf16.map { String(format: "%04x", $0) }.joined() + ">"
    }

    // MARK: Order

    @Test func movesPages() async throws {
        let changes = PDFChanges(pageCount: 3).moving([PDFPageID(2)], to: 0)
        let (new, losses, text) = try await write(PDFVersion(file: rich, changes: changes))
        #expect(new.pages.map(\.turn) == [90, 0, 0] && losses.isEmpty)
        #expect(new.marks.first?.page == PDFPageID(2) && new.form.fields.first?.places.first?.page == 1)
        for title in ["Giriş", "Раздел 1.1", "부록"] { #expect(text.contains(hex(title))) }
        // The third page was called 2, the first i, and the second 1.
        let labels = "/PageLabels << /Nums [ 0 << /S /D /St 2 >> 1 << /S /r /St 1 >> 2 << /S /D /St 1 >> ] >>"
        #expect(text.contains(labels))
    }

    @Test func deletesPagesWithEverythingOnThem() async throws {
        let changes = PDFChanges(pageCount: 3).deleting([PDFPageID(0), PDFPageID(1)])
        let (new, losses, text) = try await write(PDFVersion(file: rich, changes: changes))
        #expect(new.pages.map(\.turn) == [90] && new.marks.isEmpty && new.form.fields.isEmpty && losses.isEmpty)
        #expect(!text.contains(hex("Giriş")) && !text.contains(hex("Раздел 1.1")) && text.contains(hex("부록")))
        let before = try String(decoding: Data(contentsOf: rich), as: UTF8.self)
        for word in ["Full name", "Reviewer", "example.org"] { #expect(before.contains(word) && !text.contains(word)) }
        #expect(text.matches(of: /\/Type \/Page\s/).count == 1)
    }

    /// The line above it leads to a page that is still there.
    @Test func keepsTheRestOfTheContents() async throws {
        let changes = PDFChanges(pageCount: 3).deleting([PDFPageID(1)])
        let (new, _, text) = try await write(PDFVersion(file: rich, changes: changes))
        #expect(new.pages.count == 2 && new.form.fields.count == 7)
        #expect(text.contains(hex("Giriş")) && !text.contains(hex("Раздел 1.1")) && text.contains(hex("부록")))
    }

    @Test func removesTheDescriptionForScreenReaders() async throws {
        let tagged = try folder.write(Self.tagged, to: "tagged.pdf")
        let start = PDFChanges(pageCount: 2)
        let moved = try await write(PDFVersion(file: tagged, changes: start.moving([PDFPageID(1)], to: 0)))
        #expect(moved.1.isEmpty && moved.text.contains("(Secret heading)"))
        let less = try await write(PDFVersion(file: tagged, changes: start.deleting([PDFPageID(0)])))
        #expect(less.1 == [.tags] && !less.text.contains("(Secret heading)") && !less.text.contains("/OpenAction"))
    }

    private static let tagged = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /MarkInfo << /Marked true >> /StructTreeRoot 5 0 R /OpenAction [3 0 R /Fit] >>",
        "<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 300 300] >>",
        "<< /Type /Page /Parent 2 0 R /StructParents 0 >>",
        "<< /Type /Page /Parent 2 0 R >>",
        "<< /Type /StructTreeRoot /K 6 0 R >>",
        "<< /Type /StructElem /S /H1 /P 5 0 R /Pg 3 0 R /ActualText (Secret heading) >>",
    ])

    // MARK: Adding

    private func adding(_ files: [(URL, title: String, pages: [Int])], title: String? = nil) -> PDFVersion {
        let ids = files.map { _ in PDFSourceID() }
        let added = zip(ids, files).flatMap { id, file in file.pages.map { PDFPlacedPage.Source.file(id, page: $0) } }
        return PDFVersion(
            file: rich, changes: PDFChanges(pageCount: 3).inserting(added, at: 3),
            files: Dictionary(uniqueKeysWithValues: zip(ids, files).map { id, file in
                (id, PDFVersion.AddedFile(url: file.0, title: file.title))
            }),
            title: title
        )
    }

    @Test func mergesFilesWithTheirFormsAndContents() async throws {
        let (new, losses, text) = try await write(adding([(rich, "Ikinji", [0, 1, 2])], title: "Birinji"))
        #expect(new.pages.map(\.turn) == [0, 0, 90, 0, 0, 90] && losses == [.attachments])
        #expect(new.marks.map(\.page) == [PDFPageID(1), PDFPageID(4)])
        let names = ["name", "agree", "size", "country", "topics", "date", "signature"]
        #expect(new.form.fields.map(\.name) == names + names.map { $0 + "+1" })
        #expect(new.form.fields.map { $0.places.map(\.page) }.suffix(6) == [[3], [3, 3], [3], [3], [3], [3]])
        #expect(new.form.fields.last { $0.name == "date+1" }?.places.first?.style.text.size == 12)
        for title in ["Giriş", "Раздел 1.1", "부록"] {
            #expect(text.components(separatedBy: hex(title)).count == 3)
        }
        #expect(text.contains(hex("Birinji")) && text.contains(hex("Ikinji")))

        // Both forms can be filled in.
        let filled = folder.url.appendingPathComponent("filled.pdf")
        let changes = PDFChanges(pageCount: 6).setting(.text("a"), for: "name").setting(.text("b"), for: "name+1")
        _ = try await changer.write(PDFVersion(file: target, changes: changes), to: filled) { _ in }
        let fields = try await changer.contents(of: filled, password: nil).form.fields
        #expect(fields.filter { $0.name.hasPrefix("name") }.map(\.value.text) == ["a", "b"])
    }

    /// Of a form, only the fields on the added pages come along.
    @Test func takesSinglePages() async throws {
        let version = adding([(rich, "Bir sahypa", [2])])
        let changes = version.changes.moving([version.changes.pages[3].id], to: 1)
            .inserting([.blank(width: 200, height: 100)], at: 0)
        let (new, _, text) = try await write(PDFVersion(file: rich, changes: changes, files: version.files))
        #expect(new.pages.map(\.turn) == [0, 0, 90, 0, 90])
        #expect(new.pages.first?.area == PDFArea(x: 0, y: 0, width: 200, height: 100))
        #expect(new.form.fields.count == 7 && new.marks.count == 1)
        #expect(text.components(separatedBy: hex("부록")).count == 3)
        #expect(text.components(separatedBy: hex("Giriş")).count == 2)
    }

    @Test func addsAProtectedFile() async throws {
        let locked = folder.url.appendingPathComponent("locked.pdf")
        let passwords = try PDFPasswords(opening: "비밀")
        try await PDFProtector().protect(rich, password: nil, with: passwords, to: locked) { _ in }
        let version = adding([(locked, "locked", [0])])
        await #expect(throws: PDFError.passwordRequired) {
            try await changer.write(version, to: target) { _ in }
        }
        let files = version.files.mapValues { PDFVersion.AddedFile(url: $0.url, password: "비밀", title: $0.title) }
        #expect(try await write(PDFVersion(file: rich, changes: version.changes, files: files)).0.pages.count == 4)
    }

    /// A layer that is switched off must not appear because its file was added to another one.
    @Test func keepsLayersHidden() async throws {
        let layers = SamplePDF.file([
            "<< /Type /Catalog /Pages 2 0 R "
                + "/OCProperties << /OCGs [4 0 R 5 0 R] /D << /BaseState /OFF /ON [5 0 R] >> >> >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] "
                + "/Resources << /Properties << /L0 4 0 R /L1 5 0 R >> >> >>",
            "<< /Type /OCG /Name (Hidden) >>", "<< /Type /OCG /Name (Shown) >>",
        ])
        let file = try folder.write(layers, to: "layers.pdf")
        let (_, losses, text) = try await write(adding([(file, "one", [0]), (file, "two", [0])]))
        #expect(losses.isEmpty && text.components(separatedBy: "(Hidden)").count == 3)
        #expect(text.contains("/OCGs ["))
        // The first one brings its settings, the second one adds to them.
        #expect(text.contains("/OFF ["))
    }

    // MARK: Damaged files

    /// Whatever is in a file, the app must survive it.
    @Test func survivesDamagedFiles() async throws {
        var random = Repeatable()
        let data = try Data(contentsOf: rich)
        let digits = Array("0123456789".utf8)
        for round in 0..<150 {
            var damaged = data
            for _ in 0..<Int.random(in: 1...12, using: &random) {
                let place = Int.random(in: 0..<damaged.count, using: &random)
                // Another number is often a reference to another object. That hurts more than nonsense.
                damaged[place] = digits.contains(damaged[place]) || round % 3 == 0
                    ? digits.randomElement(using: &random) ?? 0 : damaged[place]
            }
            let file = try folder.write(damaged, to: "damaged.pdf")
            guard let contents = try? await changer.contents(of: file, password: nil) else { continue }
            let start = PDFChanges(pageCount: contents.pages.count)
            let marks = contents.marks.reduce(start) { $0.setting($1.with(color: .red)) }
            let changes = contents.form.fields.reduce(marks) { $0.setting(.text("1"), for: $1.name) }
            let fewer = changes.deleting([PDFPageID(0)])
            for flattening in [PDFVersion.Flattening.nothing, .everything] {
                try? FileManager.default.removeItem(at: target)
                let version = PDFVersion(file: file, changes: fewer, flattening: flattening)
                _ = try? await changer.write(version, to: target) { _ in }
            }
            try? FileManager.default.removeItem(at: target)
            _ = try? await changer.write(adding([(file, "x", Array(contents.pages.indices))]), to: target) { _ in }
        }
    }

    /// Some apps fill in a form and leave it to the reader to draw the answers.
    private static let withoutLooks = SamplePDF.file([
        "<< /Type /Catalog /Pages 2 0 R /AcroForm << /NeedAppearances true /Fields [4 0 R 5 0 R] "
            + "/DR << /Font << /Helv 6 0 R >> >> /DA (/Helv 12 Tf 0 g) >> >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 300] /Annots [4 0 R 5 0 R] >>",
        "<< /Type /Annot /Subtype /Widget /F 4 /FT /Tx /T (name) /V (Aman Amanow) /Rect [20 200 280 220] >>",
        "<< /Type /Annot /Subtype /Widget /F 4 /FT /Ch /T (country) /Ff 131072 /Opt [(Korea) (Russia)] /V (Korea) "
            + "/Rect [20 100 280 120] >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ])

    /// The build job opens these files with other tools and publishes pictures of them.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SAMPLE_DIR"] != nil))
    func writesSamplesForOtherTools() async throws {
        let folder = try URL(fileURLWithPath: #require(ProcessInfo.processInfo.environment["SAMPLE_DIR"]))
        let start = PDFChanges(pageCount: 3)
        let filled = start.setting(.text("Aman Amanow"), for: "name").setting(.choice("Yes"), for: "agree")
            .setting(.choice("large"), for: "size").setting(.choice("Korea"), for: "country")
            .setting(.text("30.12.2026"), for: "date").setting(.choice("t"), for: "topics")
        let versions = [
            "filled": PDFVersion(file: rich, changes: filled),
            "flat": PDFVersion(file: rich, changes: filled, flattening: .fields),
            "merged": adding([(rich, "Ikinji", [0, 1, 2])], title: "Birinji"),
            "shorter": PDFVersion(file: rich, changes: start.deleting([PDFPageID(1)])),
            "covered": PDFTextsTests.covering(try self.folder.write(PDFTextsTests.secret, to: "secret.pdf")),
            "answers": PDFVersion(
                file: try self.folder.write(Self.withoutLooks, to: "answers.pdf"), changes: PDFChanges(pageCount: 1),
                flattening: .fields
            ),
        ]
        for (name, version) in versions {
            let file = folder.appendingPathComponent("\(name).pdf")
            try? FileManager.default.removeItem(at: file)
            _ = try await changer.write(version, to: file) { _ in }
        }
    }
}
