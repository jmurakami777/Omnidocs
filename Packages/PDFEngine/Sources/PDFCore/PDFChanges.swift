import Foundation

/// A page as it is going to be saved.
public struct PDFPlacedPage: Identifiable, Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        /// Of the file that was opened, counted from 0.
        case original(Int)
        /// Of another file that the user has added.
        case file(PDFSourceID, page: Int)
        case blank(width: Double, height: Double)
    }

    public let id: PDFPageID
    public let source: Source
    /// In addition to that of the source: 0, 90, 180 or 270 degrees, clockwise.
    public let rotation: Int
    /// What is left of the page, in its own units. Nil for all of it.
    public let crop: PDFArea?

    public init(id: PDFPageID, source: Source, rotation: Int = 0, crop: PDFArea? = nil) {
        self.id = id
        self.source = source
        self.rotation = ((rotation % 360) + 360) % 360
        self.crop = crop
    }

    public func rotated(by degrees: Int) -> PDFPlacedPage {
        PDFPlacedPage(id: id, source: source, rotation: rotation + degrees, crop: crop)
    }

    public func cropped(to area: PDFArea?) -> PDFPlacedPage {
        PDFPlacedPage(id: id, source: source, rotation: rotation, crop: area)
    }
}

/// Another file whose pages were added.
public struct PDFSourceID: Hashable, Sendable {
    public let value: UUID

    public init(_ value: UUID = UUID()) {
        self.value = value
    }
}

/// Everything that is different from the file that was opened. The original stays as it is until everything is
/// written anew from it and from these changes. Because this is a value, "undo" takes an earlier one.
public struct PDFChanges: Equatable, Sendable {
    public let pages: [PDFPlacedPage]
    /// New marks, and those of the file that were changed. Later ones cover earlier ones.
    public let marks: [PDFMark]
    /// What is not written any more: deleted, or replaced by something in `marks`.
    public let removed: Set<PDFMark.Origin>
    /// By the name of the field.
    public let values: [String: PDFFieldValue]

    public init(pageCount: Int) {
        self.init(pages: (0..<pageCount).map { PDFPlacedPage(id: PDFPageID($0), source: .original($0)) })
    }

    init(
        pages: [PDFPlacedPage], marks: [PDFMark] = [], removed: Set<PDFMark.Origin> = [],
        values: [String: PDFFieldValue] = [:]
    ) {
        self.pages = pages
        self.marks = marks
        self.removed = removed
        self.values = values
    }

    private func with(
        pages: [PDFPlacedPage]? = nil, marks: [PDFMark]? = nil, removed: Set<PDFMark.Origin>? = nil,
        values: [String: PDFFieldValue]? = nil
    ) -> PDFChanges {
        PDFChanges(
            pages: pages ?? self.pages, marks: marks ?? self.marks, removed: removed ?? self.removed,
            values: values ?? self.values
        )
    }
}

// MARK: Marks

extension PDFChanges {
    /// Adds a mark, or puts it in the place of the one with the same name.
    public func setting(_ mark: PDFMark) -> PDFChanges {
        var marks = marks
        if let index = marks.firstIndex(where: { $0.id == mark.id }) { marks[index] = mark } else { marks.append(mark) }
        return with(marks: marks, removed: mark.origin.map { removed.union([$0]) })
    }

    public func deleting(_ mark: PDFMark) -> PDFChanges {
        with(marks: marks.filter { $0.id != mark.id }, removed: mark.origin.map { removed.union([$0]) })
    }

    /// What is going to be blacked out, by page.
    public var covers: [PDFPageID: [PDFArea]] {
        marks.reduce(into: [:]) { covers, mark in
            if case .cover(let areas) = mark.content { covers[mark.page, default: []] += areas }
        }
    }

    /// What can be written to a file.
    public var withoutCovers: PDFChanges { with(marks: marks.filter { !$0.isCover }) }

    public func setting(_ value: PDFFieldValue, for field: String) -> PDFChanges {
        with(values: values.merging([field: value]) { $1 })
    }
}

// MARK: Pages

extension PDFChanges {
    public func index(of page: PDFPageID) -> Int? { pages.firstIndex { $0.id == page } }

    /// A file needs at least one page, so the last ones cannot be deleted.
    public func deleting(_ deleted: Set<PDFPageID>) -> PDFChanges {
        let left = pages.filter { !deleted.contains($0.id) }
        guard !left.isEmpty else { return self }
        return with(pages: left, marks: marks.filter { !deleted.contains($0.page) })
    }

    public func rotating(_ rotated: Set<PDFPageID>, by degrees: Int) -> PDFChanges {
        with(pages: pages.map { rotated.contains($0.id) ? $0.rotated(by: degrees) : $0 })
    }

    public func cropping(_ page: PDFPageID, to area: PDFArea?) -> PDFChanges {
        with(pages: pages.map { $0.id == page ? $0.cropped(to: area) : $0 })
    }

    /// Moves pages in front of the one that is now at `index`, or to the end. They keep their order.
    public func moving(_ moved: Set<PDFPageID>, to index: Int) -> PDFChanges {
        let index = min(max(index, 0), pages.count)
        let before = pages[..<index].filter { !moved.contains($0.id) }
        let after = pages[index...].filter { !moved.contains($0.id) }
        return with(pages: before + pages.filter { moved.contains($0.id) } + after)
    }

    /// Adds pages in front of the one that is now at `index`, or at the end.
    public func inserting(_ sources: [PDFPlacedPage.Source], at index: Int) -> PDFChanges {
        // A number that was in use before must not come back, because marks and "undo" refer to it.
        let first = max(pages.map(\.id.value).max() ?? -1, marks.map(\.page.value).max() ?? -1, Self.reserved) + 1
        let new = sources.enumerated().map { PDFPlacedPage(id: PDFPageID(first + $0), source: $1) }
        let index = min(max(index, 0), pages.count)
        return with(pages: Array(pages[..<index]) + new + Array(pages[index...]))
    }

    /// The pages of the opened file have the numbers up to this one, also when they are deleted.
    private static let reserved = 1_000_000

    /// Whether pages are missing, new, turned, cropped or in another order.
    public func hasOtherPages(than original: PDFChanges) -> Bool { pages != original.pages }
}

// MARK: Undo

/// What was done, and what was undone.
public struct PDFHistory: Equatable, Sendable {
    /// More steps than anybody goes back.
    static let limit = 200

    public let present: PDFChanges
    private let past: [PDFChanges]
    private let future: [PDFChanges]

    public init(_ start: PDFChanges) {
        self.init(present: start, past: [], future: [])
    }

    private init(present: PDFChanges, past: [PDFChanges], future: [PDFChanges]) {
        self.present = present
        self.past = past
        self.future = future
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    public func changed(to next: PDFChanges) -> PDFHistory {
        if next == present { return self }
        return PDFHistory(present: next, past: Array((past + [present]).suffix(Self.limit)), future: [])
    }

    /// Goes on with the last step instead of making a new one, for example while a finger moves something.
    public func replacingLast(with next: PDFChanges) -> PDFHistory {
        PDFHistory(present: next, past: past, future: [])
    }

    public func undone() -> PDFHistory {
        guard let last = past.last else { return self }
        return PDFHistory(present: last, past: Array(past.dropLast()), future: [present] + future)
    }

    public func redone() -> PDFHistory {
        guard let next = future.first else { return self }
        return PDFHistory(present: next, past: past + [present], future: Array(future.dropFirst()))
    }
}
