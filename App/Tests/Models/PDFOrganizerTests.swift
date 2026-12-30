import Foundation
@testable import OmniDocs
import PDFCore
import StorageCore
import Testing

@MainActor
struct PDFOrganizerTests {
    private let storage: TestLibrary
    private let model: PDFModel
    private let organizer: PDFOrganizer

    init() async throws {
        storage = try await TestLibrary()
        model = try await storage.document("a\u{0C}b\u{0C}c\u{0C}d")
        let contents = try await model.prepare(for: .arranging).contents
        organizer = PDFOrganizer(
            try #require(model.stage), contents: contents, context: model.context, questions: Prompt(pause: .zero)
        )
    }

    private func page(_ number: Int) -> PDFPageID { PDFPageID(number) }
    private var order: [Int] { organizer.pages.compactMap(\.oldNumber) }

    private func file(_ name: String, _ content: String) throws -> URL {
        try storage.folder.file("Cloud/\(name)", content)
    }

    // MARK: Selection

    @Test func selectsPages() {
        organizer.toggle(page(2))
        organizer.toggle(page(0))
        #expect(organizer.selectedPages == [page(0), page(2)])
        #expect(organizer.pages(at: page(0)) == [page(0), page(2)])
        #expect(organizer.pages(at: page(1)) == [page(1)], "The menu was opened somewhere else")
        organizer.toggle(page(0))
        #expect(organizer.selection == [page(2)])
        organizer.toggleAll()
        #expect(organizer.isEverythingSelected)
        organizer.toggleAll()
        #expect(organizer.selection.isEmpty)
    }

    // MARK: Changing

    @Test func movesPages() {
        #expect(!organizer.isChanged)
        organizer.drop([page(0)], on: page(2))
        #expect(order == [1, 2, 0, 3], "Forward means behind")
        organizer.drop([page(3)], on: page(2))
        #expect(order == [1, 3, 2, 0], "Back means in front")
        organizer.drop([page(1), page(2)], on: page(0))
        #expect(order == [3, 0, 1, 2])
        organizer.drop([page(1)], on: page(1))
        organizer.drop([page(1)], on: page(9))
        #expect(order == [3, 0, 1, 2])
        #expect(organizer.isChanged)
        for _ in 1...3 { organizer.undo() }
        #expect(!organizer.isChanged && !organizer.history.canUndo)
        organizer.redo()
        #expect(order == [1, 2, 0, 3])
        #expect(organizer.origin(of: organizer.pages[0], at: 0) == "was 2")
        #expect(organizer.origin(of: organizer.pages[3], at: 3) == nil)
    }

    @Test func turnsCropsAndDeletes() async throws {
        organizer.toggleAll()
        organizer.delete(organizer.selection)
        #expect(organizer.problem == "A PDF needs at least one page.")
        organizer.rotate([page(0), page(1)], by: 90)
        organizer.rotate([page(1)], by: -180)
        organizer.crop([page(2)], to: PDFArea(x: 0, y: 0, width: 50, height: 50))
        organizer.delete([page(3)])
        #expect(organizer.selection == [page(0), page(1), page(2)])
        try await model.arrange(organizer.arrangement)
        #expect(try model.pages == ["a @90", "b @270", "c #"])
        organizer.crop([page(2)], to: nil)
        #expect(organizer.pages[2].crop == nil)
    }

    @Test func cropsSeveralPages() throws {
        organizer.addBlankPage()
        organizer.rotate([page(1)], by: 90)
        let blank = try #require(organizer.pages.last)
        #expect(organizer.cropDraft(for: blank) == nil)
        var draft = try #require(organizer.cropDraft(for: organizer.pages[1]))
        #expect(draft.page.turn == 90 && draft.result == nil)
        // The page lies on its side, so its left edge is the upper one now.
        draft.move(.init(column: .middle, row: .start), outwardsBy: -100)
        #expect(draft.result == PDFArea(x: 100, y: 0, width: 500, height: 800))
        organizer.crop([page(0), page(1), blank.id], to: draft.result)
        #expect(organizer.pages.map { $0.crop != nil } == [true, true, false, false, false])
        #expect(organizer.cropDraft(for: organizer.pages[0])?.area == draft.area)
        // A place that the pages do not have, and one that is all of them.
        organizer.crop([page(2)], to: PDFArea(x: 700, y: 0, width: 50, height: 50))
        #expect(organizer.pages[2].crop == nil)
        organizer.crop([page(0)], to: PDFArea(x: -5, y: -5, width: 900, height: 900))
        #expect(organizer.pages[0].crop == nil)
    }

    @Test func movesPagesToANumber() {
        organizer.move([page(0)], toNumber: " 3 ")
        #expect(order == [1, 2, 0, 3])
        organizer.move([page(1), page(3)], toNumber: "4")
        #expect(order == [2, 0, 1, 3])
        organizer.move([page(1), page(3)], toNumber: "1")
        #expect(order == [1, 3, 2, 0])
        #expect(organizer.problem == nil)
        for typed in ["0", "5", "x", ""] {
            organizer.move([page(0)], toNumber: typed)
            #expect(organizer.problem == "Enter a number from 1 to 4.")
        }
        #expect(order == [1, 3, 2, 0])
    }

    // MARK: Adding

    @Test func addsBlankPages() throws {
        organizer.addBlankPage()
        #expect(organizer.pages.count == 5)
        let last = try #require(organizer.pages.last)
        #expect(last.source == .blank(width: 600, height: 800))
        #expect(organizer.selection == [last.id])
        #expect(organizer.origin(of: last, at: 4) == "blank")
        // As the page before, which lies on its side now.
        organizer.rotate([page(0)], by: 90)
        organizer.toggleAll()
        organizer.toggleAll()
        organizer.toggle(page(0))
        organizer.addBlankPage()
        #expect(organizer.pages[1].source == .blank(width: 800, height: 600))
        organizer.addBlankPage()
        #expect(organizer.pages[2].source == .blank(width: 800, height: 600))
    }

    @Test func addsOtherFiles() async throws {
        let files = [
            try file("x.pdf", "x\u{0C}y"), try file("empty.pdf", ""), try file("z.pdf", "geheim|z"),
            try file("closed.pdf", "geheim|c"),
        ]
        organizer.toggle(page(1))
        let asked = organizer.questions.answer(with: [.password("?"), .password("geheim"), nil])
        await organizer.add(files)
        #expect(await asked.value == [
            .password(file: "z.pdf", isForChanges: false, isWrong: false),
            .password(file: "z.pdf", isForChanges: false, isWrong: true),
            .password(file: "closed.pdf", isForChanges: false, isWrong: false),
        ])
        #expect(organizer.problem?.hasPrefix("\"empty.pdf\" was not added.") == true)
        #expect(organizer.pages.count == 7)
        #expect(organizer.origin(of: organizer.pages[2], at: 2) == "x.pdf")
        #expect(organizer.original(organizer.pages[2]) == nil)

        // The other apps may delete their files now.
        for file in files { try FileManager.default.removeItem(at: file) }
        try await model.arrange(organizer.arrangement)
        #expect(try model.pages == ["a", "b", "x", "y", "z", "c", "d"])
        model.undo()
        #expect(model.info.pageCount == 4)
    }

    /// Whoever may only read a file may not take its pages.
    @Test func respectsTheRightsOfOtherFiles() async throws {
        let file = try file("x.pdf", "read>change|x")
        let asked = organizer.questions.answer(with: [.password("read"), .password("read"), .password("change")])
        await organizer.add([file])
        #expect(await asked.value == [
            .password(file: "x.pdf", isForChanges: false, isWrong: false),
            .password(file: "x.pdf", isForChanges: true, isWrong: false),
            .password(file: "x.pdf", isForChanges: true, isWrong: true),
        ])
        #expect(organizer.pages.count == 5)
    }

    /// Every added page is there only once, also after "undo".
    @Test func addsAfterUndo() async throws {
        await organizer.add([try file("x.pdf", "x")])
        organizer.undo()
        #expect(organizer.selection.isEmpty)
        await organizer.add([try file("y.pdf", "y")])
        try await model.arrange(organizer.arrangement)
        #expect(try model.pages == ["a", "b", "c", "d", "y"])
    }
}
