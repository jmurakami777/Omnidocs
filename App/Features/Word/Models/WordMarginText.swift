import WordCore

extension WordMargin {
    /// - Parameter hasSections: whether the file has several of them.
    func title(hasSections: Bool) -> String {
        let place = kind.place == .header ? "Header" : "Footer"
        let pages = switch kind.pages {
        case .all: place
        case .first: "\(place) of the first page"
        case .even: "\(place) of pages with even numbers"
        }
        return hasSections ? "\(pages), section \(section + 1)" : pages
    }
}

extension WordFile {
    func title(of margin: WordMargin) -> String { margin.title(hasSections: sections.count > 1) }
}
