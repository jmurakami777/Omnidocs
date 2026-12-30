import Foundation
import Observation
import PDFCore

/// The pages of a file while the user moves, turns, deletes and adds some. Nothing is written before the end.
@MainActor
@Observable
final class PDFOrganizer: Identifiable {
    /// DIN A4, the most common paper.
    private static let usualSize = PDFSize(width: 595, height: 842)

    private(set) var history: PDFHistory
    private(set) var selection: Set<PDFPageID> = []
    private(set) var additions: [PDFSourceID: PDFAddition] = [:]
    var problem: String?
    let stage: PDFStage
    let contents: PDFContents
    let questions: Prompt<PDFQuestion, PDFAnswer>

    @ObservationIgnored private let start: PDFChanges
    @ObservationIgnored private let context: PDFContext

    init(
        _ stage: PDFStage, contents: PDFContents, context: PDFContext,
        questions: Prompt<PDFQuestion, PDFAnswer> = Prompt()
    ) {
        self.questions = questions
        self.stage = stage
        self.contents = contents
        self.context = context
        start = stage.changes
        history = PDFHistory(stage.changes)
    }

    var pages: [PDFPlacedPage] { history.present.pages }
    var isChanged: Bool { history.present.hasOtherPages(than: start) }
    var arrangement: PDFArrangement { PDFArrangement(history.present, additions: additions) }

    // MARK: Undo

    private func change(_ next: PDFChanges) { go(to: history.changed(to: next)) }

    func undo() { go(to: history.undone()) }
    func redo() { go(to: history.redone()) }

    private func go(to history: PDFHistory) {
        self.history = history
        selection.formIntersection(pages.map(\.id))
    }

    // MARK: Selection

    var isEverythingSelected: Bool { selection.count == pages.count }

    func toggle(_ page: PDFPageID) { selection.formSymmetricDifference([page]) }
    func toggleAll() { selection = isEverythingSelected ? [] : Set(pages.map(\.id)) }

    /// In the order of the pages.
    var selectedPages: [PDFPageID] { pages.map(\.id).filter(selection.contains) }

    /// What a menu or a drag at this page means: all selected pages if it is one of them, or else only this one.
    func pages(at page: PDFPageID) -> Set<PDFPageID> { selection.contains(page) ? selection : [page] }

    // MARK: Changing

    func rotate(_ pages: Set<PDFPageID>, by degrees: Int) { change(history.present.rotating(pages, by: degrees)) }

    func delete(_ deleted: Set<PDFPageID>) {
        guard deleted.count < pages.count else { return problem = "A PDF needs at least one page." }
        change(history.present.deleting(deleted))
    }

    /// Moves pages in front of the one that is now at `index`, or to the end.
    func move(_ moved: Set<PDFPageID>, to index: Int) { change(history.present.moving(moved, to: index)) }

    /// Moves pages in front of another one, or behind it when they come from further up.
    func drop(_ moved: Set<PDFPageID>, on target: PDFPageID) {
        guard !moved.contains(target), let place = history.present.index(of: target),
              let first = pages.firstIndex(where: { moved.contains($0.id) }) else { return }
        move(moved, to: first < place ? place + 1 : place)
    }

    /// Nil shows the whole page again. What is hidden stays in the file.
    func crop(_ page: PDFPageID, to area: PDFArea?) { change(history.present.cropping(page, to: area)) }

    // MARK: Adding

    /// Behind the selected pages, or at the end.
    private var placeForNew: Int { pages.lastIndex { selection.contains($0.id) }.map { $0 + 1 } ?? pages.count }

    func addBlankPage() {
        let place = placeForNew, size = pages[..<place].last.flatMap(size) ?? Self.usualSize
        insert([.blank(width: size.width, height: size.height)], at: place)
    }

    /// Adds all pages of other files, one file after the other.
    func add(_ files: [URL]) async {
        for file in files {
            do {
                let addition = try await context.addition(file, questions), id = PDFSourceID()
                additions[id] = addition
                insert(addition.sources(id), at: placeForNew)
            } catch is CancellationError {
                continue
            } catch {
                problem = "\"\(file.lastPathComponent)\" was not added. \(error.localizedDescription)"
            }
        }
    }

    private func insert(_ sources: [PDFPlacedPage.Source], at place: Int) {
        change(history.present.inserting(sources, at: place))
        // The next file comes behind these pages.
        selection = Set(pages[place..<place + sources.count].map(\.id))
    }

    // MARK: Describing

    /// Of the page before it is turned or cropped here. Nil for one from another file.
    func original(_ page: PDFPlacedPage) -> PDFContents.Page? {
        page.oldNumber.flatMap { contents.pages.indices.contains($0) ? contents.pages[$0] : nil }
    }

    /// As people see it.
    private func size(of page: PDFPlacedPage) -> PDFSize? {
        if case .blank(let width, let height) = page.source { return PDFSize(width: width, height: height) }
        guard let original = original(page) else { return nil }
        return (page.crop ?? original.area).size(turn: (original.turn + page.rotation) % 360)
    }

    /// Where a page comes from. Nil for one that is where it always was.
    func origin(of page: PDFPlacedPage, at index: Int) -> String? {
        switch page.source {
        case .original(let number): number == index ? nil : "was \(stage.info.title(of: number))"
        case .file(let id, _): additions[id]?.name
        case .blank: "blank"
        }
    }
}
