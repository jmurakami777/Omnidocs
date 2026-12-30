import PDFCore
import PDFEngine
import PDFKit

/// Keeps the annotations on the pages as the editor has them. The document is only there for the screen, so nothing
/// of this is saved.
@MainActor
final class PDFPageDisplay {
    /// Something that is not in the file yet.
    private enum Item: Equatable {
        case answer(PDFFieldLook, PDFArea)
        case mark(PDFMark)

        @MainActor var annotation: PDFAnnotation {
            switch self {
            case .answer(let look, let area): PDFAnswerAnnotation(look, at: area)
            case .mark(let mark): PDFMarkAnnotation(mark)
            }
        }
    }

    /// What is different on one page.
    private struct Page: Equatable {
        /// Annotations of the file that are deleted, changed or selected, by their index.
        var hidden: Set<Int> = []
        /// Fields of the form that have another answer now.
        var answered: [PDFArea] = []
        var items: [Item] = []
    }

    private let document: PDFDocument
    private var shown: [PDFPageID: Page] = [:]
    private var added: [PDFPageID: [PDFAnnotation]] = [:]
    /// All annotations of the file, as they were before anything changed.
    private var originals: [PDFPageID: [PDFAnnotation]] = [:]
    private var hasForm = false

    init(_ document: PDFDocument) {
        self.document = document
    }

    /// PDFKit would write answers into this document, where nobody saves them.
    private func takeOver(_ form: PDFForm) {
        if hasForm { return }
        hasForm = true
        for page in Set(form.fields.flatMap(\.places).map(\.page)) {
            document.page(at: page)?.annotations.filter(\.isField).forEach { $0.isReadOnly = true }
        }
    }

    /// - Parameter withheld: a mark that something else draws at the moment.
    /// - Returns: the pages that look different now.
    func show(_ changes: PDFChanges, form: PDFForm, except withheld: PDFMark?) -> [PDFPage] {
        takeOver(form)
        var next: [PDFPageID: Page] = [:]
        for origin in changes.removed.union([withheld?.origin].compactMap(\.self)) {
            next[origin.page, default: Page()].hidden.insert(origin.index)
        }
        for field in form.fields {
            guard let value = changes.values[field.name], value != field.value else { continue }
            for place in field.places {
                guard let look = field.look(at: place, with: value) else { continue }
                next[PDFPageID(place.page), default: Page()].answered.append(place.area)
                next[PDFPageID(place.page), default: Page()].items.append(.answer(look, place.area))
            }
        }
        for mark in changes.marks where mark.id != withheld?.id {
            next[mark.page, default: Page()].items.append(.mark(mark))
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
        let before = Self.hidden(old, in: originals), after = Self.hidden(new, in: originals)
        after.subtracting(before).forEach { page.removeAnnotation(originals[$0]) }
        before.subtracting(after).forEach { page.addAnnotation(originals[$0]) }
        // Later marks lie on top of earlier ones, so everything after the first difference is added again.
        let same = zip(old.items, new.items).prefix { $0 == $1 }.count, own = added[id] ?? []
        own.dropFirst(same).forEach(page.removeAnnotation)
        let next = new.items.dropFirst(same).map(\.annotation)
        next.forEach(page.addAnnotation)
        added[id] = own.prefix(same) + next
    }

    private static func hidden(_ page: Page, in originals: [PDFAnnotation]) -> Set<Int> {
        let fields = originals.indices.filter { index in
            guard originals[index].isField else { return false }
            let area = PDFArea(originals[index].bounds)
            return page.answered.contains { $0.isSamePlace(as: area) }
        }
        return page.hidden.intersection(originals.indices).union(fields)
    }
}

extension PDFAnnotation {
    fileprivate var isField: Bool { type == "Widget" }
}

extension PDFArea {
    fileprivate func isSamePlace(as other: PDFArea) -> Bool {
        center.distance(to: other.center) < 1 && abs(width - other.width) < 1 && abs(height - other.height) < 1
    }
}
