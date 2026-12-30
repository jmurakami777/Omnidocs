import Foundation
import Observation
import PDFCore
import StorageCore

/// One PDF file on the screen: the versions the user went through, and the way around in the last one.
@MainActor
@Observable
final class PDFModel: Identifiable {
    enum Phase: Equatable {
        case opening
        case locked(isWrong: Bool)
        case ready
        case failed(String)
    }

    /// Tells the screen to go somewhere. The number makes a second jump to the same page a new one.
    struct Jump: Equatable {
        let number: Int
        let page: Int
    }

    /// What is in the file of the user.
    struct Saved: Equatable {
        let stage: PDFStage.ID
        let changes: PDFChanges
    }

    /// Every version is a file of its own, so there cannot be too many.
    static let mostStages = 6

    /// Another one after "Save as a copy".
    private(set) var path: FilePath
    /// Where new files go.
    let folder: FilePath
    let search: PDFSearch
    let context: PDFContext
    let questions: Prompt<PDFQuestion, PDFAnswer>
    private(set) var phase = Phase.opening
    /// The last one is on the screen.
    private(set) var stages: [PDFStage] = []
    private(set) var jump = Jump(number: 0, page: 0)
    /// The page that the user sees.
    var page = 0
    var problem: String?
    /// Something that the user should know, although it worked.
    var notice: String?
    /// While the next version is written, nothing can be changed.
    private(set) var isBusy = false

    /// Stages that "undo" has taken away, and what the changes in the stage before were.
    private var undone: [(stage: PDFStage, after: PDFChanges)] = []
    private var saved: Saved?
    /// What the file was like when it was opened or saved last. Another app can change it at any time.
    @ObservationIgnored private(set) var state: ItemState?
    /// The file as it was when the user opened it.
    @ObservationIgnored private var original: TemporaryCopy?
    @ObservationIgnored private var first: PDFStage?
    /// Nil when it could not be read. Then nothing is written, because that would delete the bookmarks.
    @ObservationIgnored private var remembered: PDFMemory?
    /// What the user knows already.
    @ObservationIgnored private var toldLosses: Set<PDFLoss> = []
    @ObservationIgnored private var mayBreakSignatures = false
    /// Something is open over the pages that would be lost with them, such as a new order of the pages.
    @ObservationIgnored var hasOpenDraft = false
    @ObservationIgnored var saving: Task<Void, any Error>?

    init(
        path: FilePath, folder: FilePath = FilePath(), context: PDFContext, search: PDFSearch = PDFSearch(),
        questions: Prompt<PDFQuestion, PDFAnswer> = Prompt()
    ) {
        self.path = path
        self.folder = folder
        self.context = context
        self.search = search
        self.questions = questions
    }

    var name: String { path.name }
    var stage: PDFStage? { stages.last }
    var info: PDFInfo { stage?.info ?? PDFInfo(pageCount: 0) }

    // MARK: Opening

    func open() async {
        if phase == .ready { return }
        phase = .opening
        do {
            if original == nil { original = try await makeCopy() }
            await unlock(with: nil)
        } catch {
            fail(error)
        }
    }

    private func makeCopy() async throws -> TemporaryCopy {
        let file = try await context.library.url(for: path)
        // Before the copy, so that no change goes unnoticed.
        state = try await context.library.state(of: path)
        return try await TemporaryCopy { [try file.copied(into: $0)] }
    }

    /// Nil for a file without a password.
    func unlock(with password: String?) async {
        guard let original else { return }
        do {
            let stage = try await PDFStage(original, password: password, context)
            let memory = await savedMemory()?.limited(to: stage.info.pageCount)
            try Task.checkCancellation()
            stage.bookmarks = memory?.bookmarks ?? []
            first = stage
            remembered = memory
            stages = [stage]
            saved = Saved(stage: stage.id, changes: stage.changes)
            go(to: memory?.page ?? 0)
            phase = .ready
        } catch PDFError.passwordRequired {
            phase = .locked(isWrong: false)
        } catch PDFError.wrongPassword {
            phase = .locked(isWrong: true)
        } catch {
            fail(error)
        }
    }

    /// A screen that has been closed needs no message.
    private func fail(_ error: any Error) {
        if error is CancellationError { return }
        phase = .failed(error.localizedDescription)
    }

    /// Shows why something did not work. What the user has stopped is not a problem.
    @discardableResult
    func attempt<Value>(_ work: () async throws -> Value) async -> Value? {
        do {
            return try await work()
        } catch {
            if !(error is CancellationError) { problem = error.localizedDescription }
            return nil
        }
    }

    // MARK: Moving around

    func go(to page: Int) {
        guard (0..<max(1, info.pageCount)).contains(page) else { return }
        self.page = page
        jump = Jump(number: jump.number + 1, page: page)
    }

    /// False when there is no such page.
    func go(toPageNamed name: String) -> Bool {
        guard let page = info.page(named: name) else { return false }
        go(to: page)
        return true
    }

    func find() async {
        guard let stage else { return }
        await search.run(in: stage.file, pageCount: info.pageCount, from: page)
    }

    // MARK: Before something is changed

    /// Settles everything that stands in the way, and throws `CancellationError` when the user does not want to.
    func prepare(for purpose: PDFPurpose) async throws -> PDFEditor {
        let editor = try await settleRights(for: purpose)
        if editor.contents.isSigned, !mayBreakSignatures {
            if try await questions.ask(.signed) == .copy { try await saveCopy() }
            mayBreakSignatures = true
            toldLosses.insert(.signatures)
        }
        return editor
    }

    /// Throws `CancellationError` when the user does not want to.
    func confirm(_ question: PDFQuestion) async throws {
        guard try await questions.ask(question) == .goOn else { throw CancellationError() }
    }

    /// Asks for the password for changes if the author has not allowed this to everybody.
    @discardableResult
    func settleRights(for purpose: PDFPurpose) async throws -> PDFEditor {
        guard let stage, !isBusy else { throw CancellationError() }
        let editor = try await stage.ready()
        if !stage.allows(purpose) { try await unlockForChanges(stage) }
        return editor
    }

    private func unlockForChanges(_ stage: PDFStage) async throws {
        var isWrong = false
        while true {
            let question = PDFQuestion.password(file: name, isForChanges: true, isWrong: isWrong)
            guard case .password(let password) = try await questions.ask(question) else {
                throw CancellationError()
            }
            do {
                return try await stage.unlock(with: password)
            } catch PDFError.wrongPassword {
                isWrong = true
            }
        }
    }

    // MARK: Versions

    /// Whether the shown version may only be saved as a copy.
    var isOnlyForCopy: Bool { stage?.protectedPath == path }

    var hasUnsavedChanges: Bool {
        guard let stage, let saved else { return false }
        return saved != Saved(stage: stage.id, changes: stage.changes.withoutCovers)
    }

    /// Writes the next version, opens it and shows it. "Undo" brings back the one before.
    /// - Parameters:
    ///   - changes: what the pages of the new version come from.
    ///   - password: what opens the new version.
    ///   - isForCopy: the file itself has to stay as it is.
    ///   - write: puts the file at this place.
    func advance<Value: Sendable>(
        _ title: String, to changes: PDFChanges, password: String?, isForCopy: Bool = false,
        _ write: @escaping @Sendable (URL, @escaping ProgressHandler) async throws -> (Set<PDFLoss>, Value)
    ) async throws -> Value {
        guard let old = stage, !isBusy else { throw CancellationError() }
        isBusy = true
        // The next version is made of what is there now. Whatever came later would be lost without a word.
        old.editor?.isLocked = true
        defer {
            isBusy = false
            old.editor?.isLocked = false
        }
        let name = name
        let (copy, (losses, value)) = try await context.jobs.run(title) { progress in
            try await TemporaryCopy.make { folder in
                let target = folder.appendingPathComponent(name)
                return ([target], try await write(target, progress))
            }
        }
        let covers = changes.marks.compactMap { mark in
            mark.isCover ? changes.index(of: mark.page).map { mark.with(page: PDFPageID($0)) } : nil
        }
        let next = try await PDFStage(
            copy, password: password, context, origins: changes.pages.map(\.oldNumber), covers: covers
        )
        try Task.checkCancellation()
        next.takeBookmarks(from: old)
        next.protectedPath = isForCopy ? path : old.protectedPath
        undone = []
        show(stages + [next], page: next.page(from: page))
        tell(losses)
        return value
    }

    /// Whether the file is another one than when the user opened it.
    var canRevert: Bool {
        guard let stage, let first, !isBusy else { return false }
        return stage.source != first.source || stage.changes != PDFChanges(pageCount: info.pageCount)
    }

    /// Shows the file as it was when the user opened it. "Undo" brings all changes back.
    func revert() async throws {
        guard let original, let first, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let next = try await PDFStage(original, password: first.password, context)
        next.bookmarks = first.bookmarks
        undone = []
        show(stages + [next], page: page)
    }

    private func show(_ stages: [PDFStage], page: Int) {
        self.stages = stages.suffix(Self.mostStages)
        go(to: min(page, info.pageCount - 1))
    }

    /// Says once what a changed file does not have any more.
    func tell(_ losses: Set<PDFLoss>) {
        let new = losses.subtracting(toldLosses)
        guard !new.isEmpty else { return }
        toldLosses.formUnion(new)
        PDFLoss.allCases.filter(new.contains).forEach { say($0.message) }
    }

    /// Good news and warnings can come at the same moment.
    func say(_ text: String) { notice = [notice, text].compactMap(\.self).joined(separator: "\n\n") }

    // MARK: Undo

    var canUndo: Bool { !isBusy && (stage?.editor?.history.canUndo == true || stages.count > 1) }

    var canRedo: Bool { !isBusy && (stage?.editor?.history.canRedo == true || nextStage != nil) }

    /// Only as long as nothing else was changed after "undo".
    private var nextStage: PDFStage? {
        guard let last = undone.last, last.after == stage?.changes else { return nil }
        return last.stage
    }

    /// The last mark or answer, or else everything that made the last version.
    func undo() {
        guard canUndo, let stage else { return }
        if let editor = stage.editor, editor.history.canUndo { return editor.undo() }
        let rest = Array(stages.dropLast())
        undone.append((stage, rest.last?.changes ?? stage.changes))
        show(rest, page: stage.pageBefore(page))
    }

    func redo() {
        guard canRedo else { return }
        if let editor = stage?.editor, editor.history.canRedo { return editor.redo() }
        guard let next = nextStage else { return }
        undone.removeLast()
        show(stages + [next], page: next.page(from: page))
    }

    // MARK: Saved

    /// - Parameter path: that of a new file, if it is one.
    func noteSaved(_ saved: Saved, state: ItemState, as path: FilePath? = nil) {
        self.saved = saved
        self.state = state
        guard let path else { return }
        self.path = path
        remembered = PDFMemory()
    }

    // MARK: Bookmarks and the open page

    var bookmarks: [PDFMemory.Bookmark] { stage?.bookmarks ?? [] }
    var hasBookmark: Bool { bookmarks.contains { $0.page == page } }

    func toggleBookmark() async {
        guard let stage else { return }
        if hasBookmark {
            stage.bookmarks.removeAll { $0.page == page }
        } else {
            let bookmark = PDFMemory.Bookmark(page: page, title: stage.bookmarkTitle(for: page))
            stage.bookmarks = PDFMemory(bookmarks: bookmarks + [bookmark]).bookmarks
        }
        await saveBookmarks()
    }

    func rename(_ bookmark: PDFMemory.Bookmark, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        stage?.bookmarks = bookmarks.map {
            $0.id == bookmark.id ? PDFMemory.Bookmark(page: $0.page, title: title) : $0
        }
        await saveBookmarks()
    }

    func remove(_ bookmark: PDFMemory.Bookmark) async {
        stage?.bookmarks.removeAll { $0.id == bookmark.id }
        await saveBookmarks()
    }

    private func saveBookmarks() async { await attempt { try await remember() } }

    /// So that the file opens at the same page next time. The numbers of the pages have to be those of the file,
    /// so a version that is not saved yet has to wait.
    func remember() async throws {
        guard phase == .ready, let stage, stage.id == saved?.stage else { return }
        guard let remembered else { throw StorageError.tagsUnavailable }
        let memory = PDFMemory(page: page, bookmarks: stage.bookmarks)
        if memory == remembered { return }
        try await context.library.remember(JSONEncoder().encode(memory), for: path)
        self.remembered = memory
    }

    private func savedMemory() async -> PDFMemory? {
        do {
            guard let data = try await context.library.memory(of: path) else { return PDFMemory() }
            return (try? JSONDecoder().decode(PDFMemory.self, from: data)) ?? PDFMemory()
        } catch {
            return nil
        }
    }
}
