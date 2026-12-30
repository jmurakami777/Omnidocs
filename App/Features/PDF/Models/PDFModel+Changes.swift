import Foundation
import PDFCore
import StorageCore

/// Work that touches the whole file. Each of these makes a new version, which "undo" takes back.
extension PDFModel {
    // MARK: Pages

    /// Shows the pages in their new order, together with those of other files.
    func arrange(_ arrangement: PDFArrangement) async throws {
        _ = try await prepare(for: .arranging)
        guard let stage else { return }
        let changer = context.services.changer, version = arrangement.version(of: stage)
        try await advance("Arranging the pages", to: arrangement.changes, password: stage.password) {
            // The other files have to be there until everything is written.
            defer { withExtendedLifetime(arrangement) {} }
            return (try await changer.write(version, to: $0, progress: $1), ())
        }
    }

    /// Answers and marks become a part of the page.
    func flatten(_ flattening: PDFVersion.Flattening) async throws {
        _ = try await prepare(for: .editing)
        guard let stage else { return }
        let changer = context.services.changer, version = PDFVersion(
            file: stage.source, password: stage.password, changes: stage.changes.withoutCovers, flattening: flattening
        )
        try await advance("Making the changes permanent", to: stage.changes, password: stage.password) {
            (try await changer.write(version, to: $0, progress: $1), ())
        }
    }

    // MARK: Text

    /// Makes scanned pages searchable. The words lie under the picture, where nobody sees them.
    /// - Parameter languages: such as "ko-KR". Without any, iOS finds out by itself.
    func recognizeText(in languages: [String]) async throws {
        _ = try await prepare(for: .editing)
        guard let stage else { return }
        let draft = stage.draft, file = stage.file, services = context.services
        let result = try await advance("Recognizing text", to: stage.changes, password: stage.password) {
            try await services.recognizeText(in: draft, file, languages: languages, to: $0, progress: $1)
        }
        say(result.message)
    }

    /// Removes everything under the marked areas from the file.
    /// - Parameter isForCopy: the file itself has to stay as it is, even when saving the copy fails.
    /// - Returns: the removed words that still stand somewhere else in it.
    func blackOut(isForCopy: Bool = false, removesDetails: Bool) async throws -> [PDFLeftover] {
        _ = try await prepare(for: .editing)
        guard let stage else { return [] }
        let covers = stage.changes.covers, draft = stage.draft, services = context.services
        if covers.isEmpty { return [] }
        return try await advance(
            "Blacking out", to: draft.version.changes, password: stage.password, isForCopy: isForCopy
        ) {
            try await services.blackOut(covers, in: draft, removesDetails: removesDetails, to: $0, progress: $1)
        }
    }

    /// Saves the result at once, so that the words do not stay in the file for longer than necessary. A copy never
    /// contains them, not even for a moment.
    func blackOut(inCopy isInCopy: Bool, removesDetails: Bool) async throws -> [PDFLeftover] {
        let leftovers = try await blackOut(isForCopy: isInCopy, removesDetails: removesDetails)
        let isSaved = await attempt { try await isInCopy ? saveCopy() : save() } != nil
        if isSaved, leftovers.isEmpty { say("The marked areas are black, and what was under them is gone.") }
        return leftovers
    }

    // MARK: Passwords

    /// - Parameter passwords: nil takes the protection off.
    func protect(with passwords: PDFPasswords?) async throws {
        _ = try await prepare(for: .protecting)
        guard let stage else { return }
        let draft = stage.draft, services = context.services
        try await advance(
            passwords == nil ? "Removing the password" : "Protecting \"\(name)\"", to: stage.changes,
            password: passwords.flatMap { $0.changing ?? $0.opening }
        ) { target, progress in
            (try await services.protect(draft, with: passwords, to: target, progress: progress), ())
        }
    }

    // MARK: New files

    /// Makes a new file from each group of pages, next to this one.
    func extract(_ groups: [[PDFPageID]], from arrangement: PDFArrangement) async throws {
        try await settleRights(for: .editing)
        guard let stage, !groups.isEmpty else { return }
        let changes = arrangement.changes
        let parts = groups.reduce(into: [(name: String, version: PDFVersion)]()) { parts, group in
            let others = Set(changes.pages.map(\.id)).subtracting(group), names = Set(parts.map(\.name))
            let title = Self.title(for: group.compactMap(changes.index), of: name)
            let number = (1...).first { !names.contains(FileName.numbered(title, $0)) } ?? 1
            let part = arrangement.with(changes.deleting(others)).version(of: stage)
            parts.append((FileName.numbered(title, number), part))
        }
        let title = parts.count == 1 ? "Making a new PDF" : "Making \(parts.count) new PDF files"
        let library = context.library, services = context.services, folder = folder
        let (paths, losses) = try await context.jobs.run(title) { progress in
            defer { withExtendedLifetime(arrangement) {} }
            let (copy, losses) = try await services.files(parts, progress: progress)
            let paths = try await library.create(in: folder) { work in
                try copy.items.map { try $0.copied(into: work) }
            }
            return (paths, losses)
        }
        say(paths.count == 1 ? "\"\(paths[0].name)\" is ready." : "\(paths.count) new files are ready.")
        tell(losses)
    }

    /// Such as "Şertnama, pages 1-3.pdf". A long list of pages does not fit into a name.
    static func title(for pages: [Int], of name: String) -> String {
        let stem = FileName.split(name).stem.prefix(60), list = PDFPageRanges.text(pages)
        return "\(stem), \(list.count > 30 ? "some pages" : "page\(pages.count == 1 ? "" : "s") \(list)").pdf"
    }
}
