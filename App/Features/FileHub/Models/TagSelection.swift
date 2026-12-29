import StorageCore

/// Which tags a group of files has: all of them, some or none.
struct TagSelection: Equatable {
    enum State {
        case none, some, all
    }

    private(set) var onAll: Set<Tag.ID>
    private(set) var onSome: Set<Tag.ID>

    init(_ items: [FileItem]) {
        let sets = items.map { Set($0.tags.map(\.id)) }
        let onAll = sets.dropFirst().reduce(sets.first ?? []) { $0.intersection($1) }
        self.onAll = onAll
        onSome = sets.reduce([]) { $0.union($1) }.subtracting(onAll)
    }

    func state(of tag: Tag) -> State {
        if onAll.contains(tag.id) { return .all }
        return onSome.contains(tag.id) ? .some : .none
    }

    /// Returns whether the files have the tag now.
    mutating func toggle(_ tag: Tag) -> Bool {
        onSome.remove(tag.id)
        if onAll.remove(tag.id) != nil { return false }
        onAll.insert(tag.id)
        return true
    }
}
