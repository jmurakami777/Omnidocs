import Foundation

public struct FileOrder: Equatable, Codable, Sendable {
    public enum Key: String, CaseIterable, Codable, Sendable {
        case name, date, size, kind

        /// Names start at A, everything that has a "most" starts with it.
        var startsAscending: Bool { self == .name || self == .kind }
    }

    public let key: Key
    public let isAscending: Bool

    public init(_ key: Key = .name, isAscending: Bool? = nil) {
        self.key = key
        self.isAscending = isAscending ?? key.startsAscending
    }

    /// The order after a tap on a column title: the same column turns around, another one starts fresh.
    public func selecting(_ key: Key) -> FileOrder {
        key == self.key ? FileOrder(key, isAscending: !isAscending) : FileOrder(key)
    }

    public func sorted(_ items: [FileItem]) -> [FileItem] {
        sorted(items) { $0 }
    }

    /// Folders come first in every order. Equal items are sorted by name.
    public func sorted<Element>(_ elements: [Element], by file: (Element) -> FileItem) -> [Element] {
        elements.sorted { left, right in
            let left = file(left), right = file(right)
            if left.isFolder != right.isFolder { return left.isFolder }
            let result = compare(left, right)
            guard result != .orderedSame else { return Self.compareNames(left, right) == .orderedAscending }
            return result == (isAscending ? .orderedAscending : .orderedDescending)
        }
    }

    private func compare(_ left: FileItem, _ right: FileItem) -> ComparisonResult {
        switch key {
        case .name: Self.compareNames(left, right)
        case .date: Self.compare(left.modified ?? .distantPast, right.modified ?? .distantPast)
        case .size: Self.compare(left.size, right.size)
        case .kind: Self.compare(left.typeName, right.typeName)
        }
    }

    /// "Annex 2" comes before "Annex 10", as in the Files app.
    private static func compareNames(_ left: FileItem, _ right: FileItem) -> ComparisonResult {
        left.name.compare(
            right.name,
            options: [.caseInsensitive, .numeric, .widthInsensitive, .forcedOrdering],
            locale: .current
        )
    }

    private static func compare<Value: Comparable>(_ left: Value, _ right: Value) -> ComparisonResult {
        if left == right { return .orderedSame }
        return left < right ? .orderedAscending : .orderedDescending
    }
}

public struct FileFilter: Equatable, Sendable {
    public var kinds: Set<FileKind>
    public var tags: Set<Tag.ID>
    public var isFavourite: Bool
    public var text: String

    public init(kinds: Set<FileKind> = [], tags: Set<Tag.ID> = [], isFavourite: Bool = false, text: String = "") {
        self.kinds = kinds
        self.tags = tags
        self.isFavourite = isFavourite
        self.text = text
    }

    public var isActive: Bool { self != FileFilter(text: text) }

    public func matching(_ items: [FileItem]) -> [FileItem] {
        matching(items) { $0 }
    }

    /// Within one group any choice is enough, between groups all must fit.
    public func matching<Element>(_ elements: [Element], by file: (Element) -> FileItem) -> [Element] {
        let text = SearchText.folded(text.trimmingCharacters(in: .whitespaces))
        return elements.filter { element in
            let item = file(element)
            return (kinds.isEmpty || kinds.contains(item.kind))
                && (tags.isEmpty || item.tags.contains { tags.contains($0.id) })
                && (!isFavourite || item.isFavourite)
                && (text.isEmpty || SearchText.folded(item.name).contains(text))
        }
    }
}

extension FileItem {
    /// "PDF", "DOCX"; empty for folders and for files without an extension.
    public var typeName: String {
        isFolder ? "" : FileName.split(name).fileExtension.uppercased()
    }
}
