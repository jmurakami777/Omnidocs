import Foundation
import Observation
import PDFCore
import StorageCore

/// One PDF file on the screen.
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

    let path: FilePath
    let search: PDFSearch
    private(set) var phase = Phase.opening
    private(set) var info = PDFInfo(pageCount: 0)
    private(set) var jump = Jump(number: 0, page: 0)
    private(set) var bookmarks: [PDFMemory.Bookmark] = []
    /// The page that the user sees.
    var page = 0
    var problem: String?

    private(set) var file: (any PDFFile)?
    private(set) var password: String?
    /// Another app can change the file at any time. The screen reads from a copy of its own.
    @ObservationIgnored private var copy: TemporaryCopy?
    /// Nil when it could not be read. Then nothing is written, because that would delete the bookmarks.
    @ObservationIgnored private var remembered: PDFMemory?
    @ObservationIgnored private let library: any FileLibrary
    @ObservationIgnored private let tools: any PDFTools

    init(path: FilePath, library: any FileLibrary, tools: any PDFTools, search: PDFSearch = PDFSearch()) {
        self.path = path
        self.library = library
        self.tools = tools
        self.search = search
    }

    var name: String { path.name }
    /// Where the screen reads the file.
    var source: URL? { copy?.items.first }

    // MARK: Opening

    func open() async {
        if phase == .ready { return }
        phase = .opening
        do {
            if copy == nil { copy = try await makeCopy() }
            await unlock(with: password)
        } catch {
            fail(error)
        }
    }

    private func makeCopy() async throws -> TemporaryCopy {
        let original = try await library.url(for: path), name = name
        return try await TemporaryCopy { folder in
            let copy = folder.appendingPathComponent(name)
            try FileManager.default.copyItem(at: original, to: copy)
            return [copy]
        }
    }

    /// Nil for a file without a password.
    func unlock(with password: String?) async {
        guard let source else { return }
        do {
            let file = try await tools.open(source, password: password)
            let info = await file.info()
            let memory = await savedMemory()?.limited(to: info.pageCount)
            try Task.checkCancellation()
            self.password = password
            self.file = file
            self.info = info
            remembered = memory
            bookmarks = memory?.bookmarks ?? []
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
        guard let file else { return }
        await search.run(in: file, pageCount: info.pageCount, from: page)
    }

    // MARK: Bookmarks and the open page

    var hasBookmark: Bool { bookmarks.contains { $0.page == page } }

    func toggleBookmark() async {
        if hasBookmark {
            bookmarks.removeAll { $0.page == page }
        } else {
            let title = "Page \(info.title(of: page))"
            bookmarks = PDFMemory(bookmarks: bookmarks + [PDFMemory.Bookmark(page: page, title: title)]).bookmarks
        }
        await saveBookmarks()
    }

    func rename(_ bookmark: PDFMemory.Bookmark, to title: String) async {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        bookmarks = bookmarks.map { $0.id == bookmark.id ? PDFMemory.Bookmark(page: $0.page, title: title) : $0 }
        await saveBookmarks()
    }

    func remove(_ bookmark: PDFMemory.Bookmark) async {
        bookmarks.removeAll { $0.id == bookmark.id }
        await saveBookmarks()
    }

    private func saveBookmarks() async {
        do {
            try await remember()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// So that the file opens at the same page next time.
    func remember() async throws {
        guard phase == .ready else { return }
        guard let remembered else { throw StorageError.tagsUnavailable }
        let memory = PDFMemory(page: page, bookmarks: bookmarks)
        if memory == remembered { return }
        try await library.remember(JSONEncoder().encode(memory), for: path)
        self.remembered = memory
    }

    private func savedMemory() async -> PDFMemory? {
        do {
            guard let data = try await library.memory(of: path) else { return PDFMemory() }
            return (try? JSONDecoder().decode(PDFMemory.self, from: data)) ?? PDFMemory()
        } catch {
            return nil
        }
    }
}
