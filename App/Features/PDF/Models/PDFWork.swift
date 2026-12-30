import Foundation
import PDFCore

/// What the text recognition has found.
struct PDFRecognition: Equatable, Sendable {
    /// Pages on which nothing could be copied before.
    let scanned: Int
    /// Those of them that have text now.
    let readable: Int

    var message: String {
        let pages = scanned == 1 ? "The page without text" : "\(readable) of \(scanned) pages without text"
        return "\(pages) can be searched now. Check important words, because the recognition makes mistakes."
    }
}

/// Why there is no new version.
enum PDFWorkProblem: LocalizedError {
    case everyPageHasText, noTextFound

    var errorDescription: String? {
        switch self {
        case .everyPageHasText: "Every page has text already, so nothing has to be recognized."
        case .noTextFound: "No text was recognized."
        }
    }
}

/// Work on a whole file, in the background. The new file lies at `target` when it is done.
extension PDFServices {
    /// Everything that is different, in a file of its own. Without changes it is a plain copy.
    func file(
        _ draft: PDFDraft, named name: String, progress: @escaping PDFProgress
    ) async throws -> (copy: TemporaryCopy, losses: Set<PDFLoss>) {
        let (copy, losses) = try await TemporaryCopy.make { folder -> ([URL], Set<PDFLoss>) in
            let target = folder.appendingPathComponent(name)
            if draft.isUnchanged {
                try FileManager.default.copyItem(at: draft.version.file, to: target)
                return ([target], [])
            }
            return ([target], try await changer.write(draft.version, to: target, progress: progress))
        }
        return (copy, losses)
    }

    func recognizeText(
        in draft: PDFDraft, _ file: any PDFFile, languages: [String], to target: URL,
        progress: @escaping PDFProgress
    ) async throws -> (Set<PDFLoss>, PDFRecognition) {
        var words: [PDFPageID: [PDFWord]] = [:], scanned = 0
        for page in 0..<draft.pageCount {
            try Task.checkCancellation()
            if await file.text(of: page).allSatisfy(\.isWhitespace) {
                scanned += 1
                let found = try await file.recognizedWords(on: page, languages: languages)
                if !found.isEmpty { words[PDFPageID(page)] = found }
            }
            progress(0.9 * Double(page + 1) / Double(draft.pageCount))
        }
        if scanned == 0 { throw PDFWorkProblem.everyPageHasText }
        if words.isEmpty { throw PDFWorkProblem.noTextFound }
        let version = PDFVersion(
            file: draft.version.file, password: draft.version.password, changes: draft.version.changes, words: words
        )
        let losses = try await changer.write(version, to: target) { progress(0.9 + 0.1 * $0) }
        return (losses, PDFRecognition(scanned: scanned, readable: words.count))
    }

    /// Every page with such areas becomes a picture without them. The words beside them can still be found.
    /// - Returns: the removed words that still stand somewhere else in the new file.
    func blackOut(
        _ covers: [PDFPageID: [PDFArea]], in draft: PDFDraft, removesDetails: Bool, to target: URL,
        progress: @escaping PDFProgress
    ) async throws -> (Set<PDFLoss>, [PDFLeftover]) {
        // New marks have to be in the pictures, too.
        let (copy, first) = try await file(draft, named: target.lastPathComponent) { progress(0.1 * $0) }
        let base = try copy.file(), password = draft.version.password
        let reader = try await tools.open(base, password: password)
        var images: [PDFPageID: Data] = [:], words: [PDFPageID: [PDFWord]] = [:], removed: [String] = []
        for (page, areas) in covers.sorted(by: { $0.key.value < $1.key.value }) {
            try Task.checkCancellation()
            let covered = try await reader.covering(areas, on: page.value)
            images[page] = covered.image
            words[page] = covered.words
            removed += covered.covered
            progress(0.1 + 0.6 * Double(images.count) / Double(covers.count))
        }
        let version = PDFVersion(
            file: base, password: password, changes: PDFChanges(pageCount: draft.pageCount), images: images,
            words: words, removesDetails: removesDetails
        )
        let second = try await changer.write(version, to: target) { progress(0.7 + 0.2 * $0) }
        let leftovers = try await leftovers(of: removed, in: target, password: password)
        progress(1)
        return (first.union(second), leftovers)
    }

    private func leftovers(of removed: [String], in file: URL, password: String?) async throws -> [PDFLeftover] {
        let reader = try await tools.open(file, password: password)
        var pages: [String] = []
        for page in 0..<(await reader.info().pageCount) { pages.append(await reader.text(of: page)) }
        let sideTexts = try await changer.sideTexts(of: file, password: password)
        return PDFLeftover.all(removed, pages: pages, sideTexts: sideTexts)
    }

    /// - Parameter passwords: nil takes the protection off.
    func protect(
        _ draft: PDFDraft, with passwords: PDFPasswords?, to target: URL, progress: @escaping PDFProgress
    ) async throws -> Set<PDFLoss> {
        let (copy, losses) = try await file(draft, named: target.lastPathComponent) { progress(0.5 * $0) }
        let base = try copy.file(), password = draft.version.password
        let second: PDFProgress = { progress(0.5 + 0.5 * $0) }
        if let passwords {
            try await protector.protect(base, password: password, with: passwords, to: target, progress: second)
        } else {
            try await protector.unprotect(base, password: password, to: target, progress: second)
        }
        return losses
    }

    /// One new file for each version, in a folder that disappears with the copy.
    func files(
        _ parts: [(name: String, version: PDFVersion)], progress: @escaping PDFProgress
    ) async throws -> (copy: TemporaryCopy, losses: Set<PDFLoss>) {
        let (copy, losses) = try await TemporaryCopy.make { folder -> ([URL], Set<PDFLoss>) in
            var files: [URL] = [], losses: Set<PDFLoss> = []
            for (index, part) in parts.enumerated() {
                try Task.checkCancellation()
                let file = folder.appendingPathComponent(part.name)
                losses.formUnion(try await changer.write(part.version, to: file) {
                    progress((Double(index) + $0) / Double(parts.count))
                })
                files.append(file)
            }
            return (files, losses)
        }
        return (copy, losses)
    }
}
