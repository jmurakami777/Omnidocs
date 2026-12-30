import Foundation
@testable import OmniDocs
import PDFCore
import Testing

struct PDFSplitDraftTests {
    @Test func splitsByNumbers() {
        var draft = PDFSplitDraft(pageCount: 12)
        #expect(draft.problem == PDFPageRanges.Problem.empty.localizedDescription && draft.parts.isEmpty)
        draft.typed = "1-3, 5, 8-"
        #expect(draft.problem == nil)
        #expect(draft.parts == [0...2, 4...4, 7...11])
        #expect(draft.summary == "3 new files with the pages 1-3, 5, 8-12. This file stays as it is.")
        draft.typed = "2"
        #expect(draft.summary == "1 new file with the pages 2. This file stays as it is.")
        draft.typed = "13"
        #expect(draft.problem == "The file has no page \"13\".")
    }

    @Test func splitsIntoEqualParts() {
        var draft = PDFSplitDraft(pageCount: 450)
        draft.way = .equally
        #expect(draft.problem == "These are more than 200 files.")
        draft.size = 60
        #expect(draft.problem == nil)
        #expect(draft.parts.count == 8 && draft.parts.last == 420...449)
        #expect(draft.summary.contains("8 new files with the pages 1-60, 61-120,"))
        #expect(draft.summary.contains("301-360 and so on. This file"))
    }
}

struct PDFCropDraftTests {
    private typealias Handle = PDFCropDraft.Handle

    /// Shown half as large, and lying on its left side.
    private let turned = PDFContents.Page(area: PDFArea(x: 10, y: 20, width: 600, height: 800), turn: 270)

    @Test func dragsEdgesAndCorners() {
        let page = PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 600, height: 800))
        let placement = PDFPlacement(page, width: 300)
        var draft = PDFCropDraft(page, area: nil)
        #expect(Handle.all.count == 8 && Set(Handle.all.map(\.title)).count == 8)
        #expect(draft.result == nil)
        draft.drag(Handle(column: .start, row: .start), to: PDFPoint(x: 50, y: 100), in: placement)
        #expect(draft.result == PDFArea(x: 100, y: 0, width: 500, height: 600))
        draft.drag(Handle(column: .end, row: .middle), to: PDFPoint(x: 200, y: 0), in: placement)
        #expect(draft.result == PDFArea(x: 100, y: 0, width: 300, height: 600))
        #expect(draft.place(of: Handle(column: .middle, row: .end), in: placement) == PDFPoint(x: 125, y: 400))
        // Never beside the page, and never too small.
        draft.drag(Handle(column: .start, row: .middle), to: PDFPoint(x: 900, y: 0), in: placement)
        #expect(draft.area.width == 36)
        draft.drag(Handle(column: .end, row: .end), to: PDFPoint(x: 900, y: 900), in: placement)
        #expect(draft.area.right == 600 && draft.area.y == 0)
        draft.reset()
        #expect(draft.result == nil)
    }

    @Test func turnsWithThePage() {
        let placement = PDFPlacement(turned, width: 400)
        var draft = PDFCropDraft(turned, area: nil)
        draft.drag(Handle(column: .start, row: .middle), to: PDFPoint(x: 100, y: 0), in: placement)
        // What is on the left on the screen is the upper end of the page.
        #expect(draft.area.top == 620 && draft.area.y == 20 && draft.area.width == 600)
        #expect(draft.place(of: Handle(column: .start, row: .start), in: placement) == PDFPoint(x: 100, y: 0))
        draft.move(Handle(column: .start, row: .middle), outwardsBy: 50)
        #expect(draft.area.top == 670)
        draft.move(Handle(column: .start, row: .middle), outwardsBy: 500)
        #expect(draft.result == nil)
    }
}

@MainActor
struct PDFFormTextTests {
    private static func field(
        _ name: String, _ kind: PDFField.Kind = .text(isMultiline: false, limit: nil), page: Int = 0,
        isRequired: Bool = false, _ value: PDFFieldValue = .text("")
    ) -> PDFField {
        let place = PDFField.Place(page: page, area: PDFArea(x: 0, y: 0, width: 9, height: 9))
        return PDFField(name: name, kind: kind, places: [place], isRequired: isRequired, value: value)
    }

    @Test func groupsFieldsByPage() {
        let hidden = PDFField(name: "hidden", kind: .text(isMultiline: false, limit: nil), places: [], value: .text(""))
        let form = PDFForm([
            Self.field("c", page: 3), Self.field("a"), hidden, Self.field("send", .button), Self.field("b", page: 3),
        ])
        #expect(form.groups.map(\.page) == [0, 3])
        #expect(form.groups.map { $0.fields.count } == [1, 2])
        #expect(form.canFill)
        #expect(PDFForm([Self.field("s", .signature)]).canFill)
        #expect(!PDFForm([Self.field("send", .button), hidden]).canFill)
    }

    @Test func saysWhatIsMissing() {
        let format = PDFDateFormat("dd.mm.yyyy")
        let form = PDFForm([
            Self.field("name", isRequired: true), Self.field("place", isRequired: true),
            Self.field("day", .date(format: format.pattern)), Self.field("note"),
        ])
        let start = PDFChanges(pageCount: 1)
        #expect(form.summary(of: start) == "2 required fields are empty.")
        let wrong = start.setting(.text("Öwezow"), for: "name").setting(.text("morgen"), for: "day")
        #expect(form.summary(of: wrong) == "1 required field is empty, 1 answer does not fit.")
        let complete = wrong.setting(.text("Aşgabat"), for: "place").setting(.text("30.12.2026"), for: "day")
        #expect(form.summary(of: complete) == nil)
    }

    @Test func choosesSeveralLines() {
        #expect(PDFFieldValue.choices(["a"]).toggling("b") == .choices(["a", "b"]))
        #expect(PDFFieldValue.choices(["a", "b"]).toggling("a") == .choices(["b"]))
        #expect(PDFFieldValue.text("").toggling("a") == .choices(["a"]))
    }

    /// Shortly after midnight in Seoul it is still yesterday in Greenwich, but the form gets the day of Seoul.
    @Test func knowsTheDayOfTheUser() throws {
        let seoul = try #require(TimeZone(identifier: "Asia/Seoul"))
        let moment = Date(timeIntervalSince1970: 1_798_556_400)
        #expect(PDFDateFormat("dd.mm.yyyy HH:MM").text(for: moment) == "29.12.2026 15:00")
        #expect(PDFDateFormat("dd.mm.yyyy HH:MM").text(for: PDFDay.now(moment, in: seoul)) == "30.12.2026 00:00")
    }

    @Test func remembersLanguages() throws {
        let store = try #require(UserDefaults(suiteName: "PDFFormTextTests-\(UUID().uuidString)"))
        #expect(PDFPreferences(store: store).languages == [])
        PDFPreferences(store: store).languages = ["ko-KR", "ru-RU"]
        #expect(PDFPreferences(store: store).languages == ["ko-KR", "ru-RU"])
    }
}
