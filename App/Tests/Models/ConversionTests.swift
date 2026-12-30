import Foundation
@testable import OmniDocs
import PDFCore
import SheetCore
import StorageCore
import Testing

@MainActor
struct ConversionTests {
    private let storage: TestLibrary
    private let hub: HubModel

    init() async throws {
        storage = try await TestLibrary()
        hub = try storage.hub()
    }

    private func draft(_ names: String...) async throws -> ConversionDraft? {
        var items: [FileItem] = []
        for name in names { items.append(try await storage.item(name)) }
        return ConversionDraft(items)
    }

    private func convert(_ name: String, to target: ConversionTarget) async throws {
        var draft = try #require(try await draft(name))
        draft.target = target
        await hub.convert(draft)
    }

    @Test func knowsWhatIsPossible() async throws {
        for name in ["a.docx", "b.docx", "c.xlsx", "d.csv", "e.png", "f.svg", "g.doc", "h.pdf", "i.jpg"] {
            try storage.file(name, "1")
        }
        #expect(try await draft("a.docx", "b.docx")?.targets == [.pdf, .txt])
        #expect(try await draft("a.docx", "c.xlsx")?.targets == [.pdf])
        #expect(try await draft("c.xlsx")?.targets == [.pdf, .csv])
        #expect(try await draft("d.csv")?.targets == [.xlsx, .pdf])
        #expect(try await draft("h.pdf")?.targets == [.png, .jpeg, .txt])
        #expect(try await draft("f.svg") == nil)
        #expect(try await draft("g.doc") == nil)
        #expect(try await draft("a.docx", "h.pdf")?.targets == [.txt])
        #expect(try await draft("d.csv", "h.pdf") == nil)
        #expect(ConversionDraft([]) == nil)
        #expect(try await draft("e.png", "i.jpg")?.groups.count == 1)
        #expect(try await draft("a.docx", "b.docx")?.groups.count == 2)
    }

    @Test func bringsOldWorkbooksUpToDate() async throws {
        try storage.file("x/Hasabat.xls")
        let sample = URL(filePath: #filePath).appending(
            path: "../../../../Packages/OfficeEngine/Tests/SheetCoreTests/Files/old.xls"
        )
        try Data(contentsOf: sample.standardizedFileURL).write(to: storage.url("x/Hasabat.xls"))
        try await convert("x/Hasabat.xls", to: .xlsx)
        #expect(hub.problem == nil)
        let book = try Workbook(storage.url("x/Hasabat.xlsx"))
        #expect(book.sheets.map(\.name) == ["Býujet", "Empty", "Secret"])
        #expect(book.sheets[0].grid[cell("A3")]?.value == .text("서울"))
    }

    @Test func turnsTablesIntoWorkbooksAndBack() async throws {
        try storage.file("x/Býujet.csv", "Ady;Kod;Jemi\r\nŞa;007;1,5\r\n서울;010;2\r\n")
        try await convert("x/Býujet.csv", to: .xlsx)
        #expect(hub.problem == nil)
        #expect(hub.notice?.message == "\"Býujet.xlsx\" is ready")
        let url = storage.url("x/Býujet.xlsx"), book = try Workbook(url)
        #expect(book.sheets.map(\.name) == ["Býujet"])
        #expect(book.sheets[0].grid[cell("B2")]?.value == .text("007"), "No zero is lost")

        try await convert("x/Býujet.xlsx", to: .csv)
        #expect(try await storage.names("x") == ["Býujet 2.csv", "Býujet.csv", "Býujet.xlsx"])
        let text = try storage.text("x/Býujet 2.csv")
        #expect(text.contains("Şa,007,1.5") && text.contains("서울,010,2"))
        try await convert("x/Býujet.xlsx", to: .pdf)
        #expect(try storage.text("x/Býujet.pdf") == "Býujet")
    }

    @Test func eachSheetBecomesAFile() async throws {
        try DemoSheet.write(to: storage.url("Plan.xlsx"))
        var draft = try #require(try await draft("Plan.xlsx"))
        (draft.target, draft.separator) = (.csv, .semicolon)
        await hub.convert(draft)
        #expect(hub.notice?.message == "2 new files are ready")
        #expect(try await storage.names() == ["Plan - Býujet.csv", "Plan - Делегация.csv", "Plan.xlsx"])
    }

    @Test func picturesBecomeOneFileOrSeveral() async throws {
        for name in ["a.png", "b.jpg"] { try storage.file(name, name) }
        var draft = try #require(try await draft("b.jpg", "a.png"))
        await hub.convert(draft)
        #expect(try storage.text("b.pdf") == "b.jpg\u{0C}a.png")
        draft.isJoined = false
        await hub.convert(draft)
        #expect(try await storage.names() == ["a.pdf", "a.png", "b 2.pdf", "b.jpg", "b.pdf"])
    }

    @Test func pagesBecomePicturesAndText() async throws {
        try storage.file("One.pdf", "Salam")
        try storage.file("Many.pdf", "geheim|Bir\u{0C}Два\u{0C}셋")
        try await convert("One.pdf", to: .jpeg)
        #expect(try storage.text("One.jpg") == "jpeg 200 Salam")

        let asked = hub.pdfQuestions.answer(with: [.password("geheim")])
        try await convert("Many.pdf", to: .png)
        #expect(await asked.value.count == 1)
        #expect(try await storage.names("Many") == ["Many 1.png", "Many 2.png", "Many 3.png"])
        #expect(try storage.text("Many/Many 3.png") == "png 200 셋")

        try await convert("One.pdf", to: .txt)
        #expect(try storage.text("One.txt") == "Salam")
    }

    @Test func goesOnAfterAFailure() async throws {
        try storage.file("Scan.pdf", " ")
        try storage.file("Good.pdf", "Tekst")
        var draft = try #require(try await draft("Scan.pdf", "Good.pdf"))
        draft.target = .txt
        await hub.convert(draft)
        #expect(hub.notice?.message == "\"Good.txt\" is ready")
        #expect(hub.problem?.message.contains("Scan.pdf: It holds no text") == true)
        #expect(try await storage.names() == ["Good.pdf", "Good.txt", "Scan.pdf"])
    }

    @Test func convertsWordAndSlides() async throws {
        try storage.word("Hat.docx", "Salam")
        try await convert("Hat.docx", to: .txt)
        try await convert("Hat.docx", to: .pdf)
        #expect(try storage.text("Hat.txt").contains("Salam") && storage.text("Hat.pdf").hasPrefix("Hat\n"))
        try DemoSlides.write(to: storage.url("Plan.pptx"), picture: Data())
        try await convert("Plan.pptx", to: .pdf)
        #expect(try !storage.text("Plan.pdf").isEmpty && hub.problem == nil)
    }
}
