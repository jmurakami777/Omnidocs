import Foundation
import Observation
import PDFCore

extension PDFPlacedPage {
    /// The number that it has in the file that was opened. Nil for a page from somewhere else.
    var oldNumber: Int? { if case .original(let number) = source { number } else { nil } }
}

/// A file and what is different from it, for work in the background.
struct PDFDraft: Sendable {
    let version: PDFVersion
    /// Of the file, without the changes.
    let pageCount: Int

    /// Whether a plain copy of the file says the same.
    var isUnchanged: Bool { version.changes == PDFChanges(pageCount: pageCount) }
}

/// One version of a PDF: a copy that no other app changes, and what the user has done to its pages since.
/// Work that touches the whole file, such as moving pages, makes the next stage.
@MainActor
@Observable
final class PDFStage: Identifiable {
    /// The file can be shown, but something in it is not as it should be.
    struct ReadOnly: LocalizedError {
        let reason: String

        var errorDescription: String? { "This PDF can be read, but not changed. \(reason)" }
    }

    let id = UUID()
    /// Where the copy lies.
    let source: URL
    /// The number that each page had in the stage before. Nil for a new page. Empty when the stage before does not
    /// matter.
    let origins: [Int?]
    private(set) var password: String?
    private(set) var file: any PDFFile
    private(set) var info: PDFInfo
    private(set) var protection: PDFProtection?
    /// Nil until it is clear what can be changed. The user can read in the meantime.
    private(set) var editor: PDFEditor?
    var bookmarks: [PDFMemory.Bookmark] = []

    @ObservationIgnored private let copy: TemporaryCopy
    @ObservationIgnored private let services: PDFServices
    @ObservationIgnored private var preparation: Task<Void, any Error>?

    /// - Parameters:
    ///   - copy: holds the file and nothing else.
    ///   - covers: areas from the stage before that are still to be blacked out.
    init(
        _ copy: TemporaryCopy, password: String?, _ context: PDFContext, origins: [Int?] = [], covers: [PDFMark] = []
    ) async throws {
        guard let source = copy.items.first else { throw PDFError.cannotOpen }
        let file = try await context.services.tools.open(source, password: password)
        info = await file.info()
        self.copy = copy
        self.source = source
        self.password = password
        self.file = file
        self.origins = origins
        services = context.services
        preparation = Task { try await prepare(covers: covers, preferences: context.preferences) }
    }

    private func prepare(covers: [PDFMark], preferences: PDFPreferences) async throws {
        do {
            protection = try await services.protector.protection(of: source, password: password)
            let contents = try await services.changer.contents(of: source, password: password)
            // Otherwise a mark could end up on another page than the one on the screen.
            guard contents.pages.count == info.pageCount else { throw PDFError.damaged }
            editor = PDFEditor(
                contents: contents, covers: covers, preferences: preferences, measure: services.measure
            )
        } catch {
            throw ReadOnly(reason: error.localizedDescription)
        }
    }

    /// Waits until something can be changed, or explains why it cannot.
    func ready() async throws -> PDFEditor {
        try await preparation?.value
        guard let editor else { throw ReadOnly(reason: PDFError.cannotOpen.localizedDescription) }
        return editor
    }

    var changes: PDFChanges { editor?.changes ?? PDFChanges(pageCount: info.pageCount) }

    /// What can be written to a file. Areas to black out are only marked so far.
    var draft: PDFDraft {
        PDFDraft(
            version: PDFVersion(file: source, password: password, changes: changes.withoutCovers),
            pageCount: info.pageCount
        )
    }

    // MARK: Rights

    func allows(_ purpose: PDFPurpose) -> Bool {
        guard let protection, !protection.isOwner else { return true }
        return purpose.permissions.contains { protection.allows($0) }
    }

    /// With the password for changes everything is allowed.
    func unlock(with password: String) async throws {
        let protection = try await services.protector.protection(of: source, password: password)
        guard protection?.isOwner != false else { throw PDFError.wrongPassword }
        file = try await services.tools.open(source, password: password)
        info = await file.info()
        self.password = password
        self.protection = protection
    }

    // MARK: Pages

    /// Where a page of this stage was in the one before.
    func pageBefore(_ page: Int) -> Int {
        // A new page came after some old one.
        origins.isEmpty ? page : origins.prefix(page + 1).compactMap(\.self).last ?? 0
    }

    /// Where a page of the stage before is in this one.
    func page(from old: Int) -> Int {
        origins.firstIndex(of: old) ?? min(old, info.pageCount - 1)
    }

    /// The name that a bookmark has until the user gives it another one.
    func bookmarkTitle(for page: Int) -> String { "Page \(info.title(of: page))" }

    /// Takes the bookmarks along to the new numbers of their pages. Those of deleted pages are gone.
    func takeBookmarks(from old: PDFStage) {
        bookmarks = PDFMemory(bookmarks: old.bookmarks.compactMap { bookmark in
            guard let page = origins.firstIndex(of: bookmark.page) else { return nil }
            let isUnnamed = bookmark.title == old.bookmarkTitle(for: bookmark.page)
            return PDFMemory.Bookmark(page: page, title: isUnnamed ? bookmarkTitle(for: page) : bookmark.title)
        }).bookmarks
    }
}
