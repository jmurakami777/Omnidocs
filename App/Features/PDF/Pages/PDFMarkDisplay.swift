import PDFCore
import PDFEngine
import PDFKit

/// Keeps the annotations on the pages as the editor has them. The document is only there for the screen, so nothing
/// of this is saved.
@MainActor
final class PDFMarkDisplay {
    /// What is different on one page.
    private struct Page: Equatable {
        /// Annotations of the file that are deleted, changed or selected, by their index.
        var hidden: Set<Int> = []
        var marks: [PDFMark] = []
    }

    private let document: PDFDocument
    private var shown: [PDFPageID: Page] = [:]
    private var added: [PDFPageID: [PDFMarkAnnotation]] = [:]
    /// All annotations of the file, as they were before anything changed.
    private var originals: [PDFPageID: [PDFAnnotation]] = [:]

    init(_ document: PDFDocument) {
        self.document = document
    }

    /// - Parameter withheld: a mark that something else draws at the moment.
    /// - Returns: the pages that look different now.
    func show(_ changes: PDFChanges, except withheld: PDFMark?) -> [PDFPage] {
        var next: [PDFPageID: Page] = [:]
        for origin in changes.removed.union([withheld?.origin].compactMap(\.self)) {
            next[origin.page, default: Page()].hidden.insert(origin.index)
        }
        for mark in changes.marks where mark.id != withheld?.id {
            next[mark.page, default: Page()].marks.append(mark)
        }
        let old = shown
        shown = next
        return Set(old.keys).union(next.keys).compactMap { id in
            let before = old[id] ?? Page(), after = next[id] ?? Page()
            guard before != after, let page = document.page(at: id.value) else { return nil }
            change(page, id, from: before, to: after)
            return page
        }
    }

    private func change(_ page: PDFPage, _ id: PDFPageID, from old: Page, to new: Page) {
        let originals = originals[id] ?? page.annotations
        self.originals[id] = originals
        for index in new.hidden.subtracting(old.hidden) where originals.indices.contains(index) {
            page.removeAnnotation(originals[index])
        }
        for index in old.hidden.subtracting(new.hidden) where originals.indices.contains(index) {
            page.addAnnotation(originals[index])
        }
        // Later marks lie on top of earlier ones, so everything after the first difference is added again.
        let same = zip(old.marks, new.marks).prefix { $0 == $1 }.count, own = added[id] ?? []
        own.dropFirst(same).forEach(page.removeAnnotation)
        let next = new.marks.dropFirst(same).map { PDFMarkAnnotation($0) }
        next.forEach(page.addAnnotation)
        added[id] = own.prefix(same) + next
    }
}
