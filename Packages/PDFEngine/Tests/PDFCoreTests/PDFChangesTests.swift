import Foundation
import PDFCore
import Testing

struct PDFChangesTests {
    private let start = PDFChanges(pageCount: 5)

    private func mark(on page: Int, origin: Int? = nil) -> PDFMark {
        PDFMark(
            page: PDFPageID(page), content: .rectangle, area: PDFArea(x: 0, y: 0, width: 10, height: 10), color: .red,
            origin: origin.map { PDFMark.Origin(page: PDFPageID(page), index: $0) }
        )
    }

    private func order(_ changes: PDFChanges) -> [Int] { changes.pages.map(\.id.value) }

    @Test func marksReplaceThoseOfTheFile() {
        let old = mark(on: 1, origin: 4), new = mark(on: 2)
        let changes = start.setting(new).setting(old).setting(old.with(color: .blue))
        #expect(changes.marks.map(\.id) == [new.id, old.id])
        #expect(changes.marks.last?.color == .blue)
        #expect(changes.removed == [PDFMark.Origin(page: PDFPageID(1), index: 4)])
        // It is gone from the list, and it is not taken from the file again.
        let deleted = changes.deleting(old).deleting(new)
        #expect(deleted.marks.isEmpty && deleted.removed == changes.removed)
    }

    @Test func pagesKeepTheirNumbers() {
        let ids = { (values: Int...) in Set(values.map(PDFPageID.init)) }
        #expect(order(start.moving(ids(0, 3), to: 5)) == [1, 2, 4, 0, 3])
        #expect(order(start.moving(ids(4), to: 0)) == [4, 0, 1, 2, 3])
        #expect(order(start.moving(ids(1, 2), to: 2)) == [0, 1, 2, 3, 4])
        #expect(order(start.setting(mark(on: 1)).deleting(ids(1, 4))) == [0, 2, 3])
        #expect(start.setting(mark(on: 1)).deleting(ids(1)).marks.isEmpty)
        #expect(start.deleting(ids(0, 1, 2, 3, 4)) == start)
        #expect(start.hasOtherPages(than: start.setting(mark(on: 0))) == false)
        #expect(start.rotating(ids(2), by: 90).hasOtherPages(than: start))
    }

    @Test func pagesTurnAndAreCropped() {
        let page = PDFPageID(2), area = PDFArea(x: 1, y: 2, width: 3, height: 4)
        let changes = start.rotating([page], by: -90).rotating([page], by: -180).cropping(page, to: area)
        #expect(changes.pages[2].rotation == 90 && changes.pages[2].crop == area)
        #expect(changes.rotating([page], by: 270).cropping(page, to: nil) == start)
    }

    @Test func newPagesGetNewNumbers() {
        let source = PDFSourceID()
        let blank = PDFPlacedPage.Source.blank(width: 595, height: 842)
        let changes = start.inserting([.file(source, page: 7), blank], at: 1)
        #expect(changes.pages.map(\.source) == [
            .original(0), .file(source, page: 7), blank, .original(1), .original(2), .original(3), .original(4),
        ])
        #expect(Set(order(changes)).count == 7)
        let again = changes.deleting([changes.pages[1].id, changes.pages[2].id]).inserting([blank], at: 99)
        #expect(again.pages.last?.source == blank)
        #expect(again.index(of: PDFPageID(4)) == 4)
        #expect(!order(start).contains(again.pages.last?.id.value ?? 0))
    }

    @Test func goesBackAndForth() {
        let one = start.setting(mark(on: 0)), two = one.setting(mark(on: 1))
        let history = PDFHistory(start).changed(to: one).changed(to: two).changed(to: two)
        #expect(history.undone().present == one)
        #expect(history.undone().undone().present == start)
        #expect(!history.undone().undone().canUndo && history.undone().undone().undone().present == start)
        #expect(history.undone().undone().redone().redone() == history)
        #expect(!history.canRedo && history.redone() == history)
        // Something new after "undo" ends the other way.
        #expect(!history.undone().changed(to: start).canRedo)
        #expect(history.replacingLast(with: start).undone().present == one)
    }

    @Test func forgetsWhatIsLongAgo() {
        let history = (0..<300).reduce(PDFHistory(start)) { history, _ in
            history.changed(to: history.present.setting(mark(on: 0)))
        }
        let steps = sequence(first: history) { $0.canUndo ? $0.undone() : nil }
        #expect(steps.reduce(0) { count, _ in count + 1 } == 201)
    }
}

struct PDFPageRangesTests {
    @Test(arguments: [
        ("1-3, 5, 8-", [0...2, 4...4, 7...9]), ("5-3", [2...4]), (" 2 \u{2013} 4 ;10", [1...3, 9...9]), ("-2", [0...1]),
    ])
    func readsRanges(text: String, expected: [ClosedRange<Int>]) throws {
        #expect(try PDFPageRanges.parse(text, pageCount: 10) == expected)
    }

    @Test func explainsWhatIsWrong() {
        for (text, problem) in [
            ("", PDFPageRanges.Problem.empty), (" , ", .empty), ("1-3-5", .unclear("1-3-5")), ("a", .unclear("a")),
            ("-", .unclear("-")), ("0", .noSuchPage("0")), ("3-11", .noSuchPage("3-11")),
        ] {
            #expect(throws: problem) { try PDFPageRanges.parse(text, pageCount: 10) }
            #expect(problem.errorDescription?.isEmpty == false)
        }
    }

    @Test func cutsIntoEqualParts() {
        #expect(PDFPageRanges.every(4, pageCount: 10) == [0...3, 4...7, 8...9])
        #expect(PDFPageRanges.every(0, pageCount: 2) == [0...0, 1...1])
        #expect(PDFPageRanges.every(3, pageCount: 0).isEmpty)
    }

    @Test func writesRanges() {
        #expect(PDFPageRanges.text([0, 1, 2, 4, 7, 8]) == "1-3, 5, 8-9")
        #expect(PDFPageRanges.text([]).isEmpty)
    }
}

struct PDFFieldTests {
    private func field(_ kind: PDFField.Kind, isRequired: Bool = false, name: String = "a", y: Double = 0) -> PDFField {
        PDFField(
            name: name, kind: kind, places: [PDFField.Place(page: 0, area: PDFArea(x: 0, y: y, width: 50, height: 12))],
            isRequired: isRequired, value: .text("")
        )
    }

    @Test func checksWhatIsTyped() {
        let text = field(.text(isMultiline: false, limit: 5), isRequired: true)
        #expect(text.problem(with: .text("  ")) != nil)
        #expect(text.problem(with: .text("Çözgü")) == nil)
        #expect(text.problem(with: .text("Çözgüt")) == "Only 5 characters fit here.")

        let date = field(.date(format: "dd.mm.yyyy"))
        #expect(date.problem(with: .text("31.12.2026")) == nil)
        #expect(date.problem(with: .text("")) == nil)
        #expect(date.problem(with: .text("31.02.2026")) == "Enter a date like 30.12.2026.")

        let list = field(.list([PDFField.Option(value: "KR", title: "Korea")], canType: false))
        #expect(list.problem(with: .choice("KR")) == nil)
        #expect(list.problem(with: .choice("TM")) != nil)
        #expect(field(.list([], canType: true)).problem(with: .choice("TM")) == nil)
        #expect(field(.radio([]), isRequired: true).problem(with: .choice(nil)) != nil)
        #expect(field(.radio([])).problem(with: .choice("x")) != nil)
        #expect(field(.number(PDFNumberFormat(decimals: 2))).problem(with: .text("12a")) == "Enter a number.")
        #expect(field(.checkbox(on: "Yes")).problem(with: .choice("Yes")) == nil)
    }

    @Test(arguments: [("12", 12.0), ("1 234,5", 1234.5), ("1,234.5", 1234.5), ("1.234,5", 1234.5), ("-3.25", -3.25)])
    func readsNumbers(text: String, expected: Double) {
        #expect(PDFNumberFormat.number(from: text) == expected)
    }

    @Test func refusesWhatIsNoNumber() {
        for text in ["", "a", "1e999", "nan", "-", "."] { #expect(PDFNumberFormat.number(from: text) == nil) }
    }

    @Test func writesNumbers() {
        #expect(PDFNumberFormat(decimals: 2, separator: ",").text(for: 1_234_567.891) == "1,234,567.89")
        #expect(PDFNumberFormat(decimals: 2, separator: ".", point: ",").text(for: -1234.5) == "-1.234,50")
        #expect(PDFNumberFormat(decimals: 0, separator: " ").text(for: 999) == "999")
        #expect(PDFNumberFormat(decimals: 1).text(for: -0.01) == "0.0")
        let won = PDFNumberFormat(decimals: 0, separator: ",", currency: "\u{20A9}", isCurrencyFirst: true)
        #expect(won.text(for: 50000) == "\u{20A9}50,000")
    }

    /// Acrobat swaps the letters for months and minutes.
    @Test func writesDates() throws {
        let date = try #require(PDFDateFormat("yyyy-mm-dd HH:MM").date(from: "2026-12-30 07:05"))
        #expect(PDFDateFormat("d.m.yy HH:MM").text(for: date) == "30.12.26 07:05")
        #expect(PDFDateFormat("mm/dd/yyyy h:MM tt").text(for: date) == "12/30/2026 7:05 AM")
    }

    @Test func readsAFormFromTopToBottom() throws {
        let low = field(.text(isMultiline: false, limit: nil), isRequired: true, name: "form.low", y: 100)
        let high = field(.checkbox(on: "On"), name: "form.high", y: 700)
        let sign = field(.signature, isRequired: true, name: "sign", y: 20)
        let form = PDFForm([sign, low, high])
        #expect(form.fields.map(\.label) == ["high", "low", "sign"])
        #expect(form.field(at: PDFPoint(x: 10, y: 705), page: 0)?.field == high)
        #expect(form.field(at: PDFPoint(x: 10, y: 705), page: 1) == nil)

        let changes = PDFChanges(pageCount: 1)
        // Nobody can sign here, so a missing signature is no mistake.
        #expect(form.problems(in: changes) == ["form.low": "This field must be filled in."])
        let filled = changes.setting(.text("김민수"), for: "form.low").setting(.choice("On"), for: "form.high")
        #expect(form.problems(in: filled).isEmpty)
        #expect(form.value(of: high, in: filled).text == "On")
        #expect(PDFField(name: "x", title: "Ady", kind: .button, places: [], value: .choice(nil)).label == "Ady")
    }
}
