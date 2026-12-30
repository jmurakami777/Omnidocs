import OOXMLCore

/// What stays of bookmarks and fields when a part of their text has been deleted.
enum Halves {
    private struct Name: Hashable {
        let kind: Substring
        let id: String?

        init(kind: Substring, id: String?) { (self.kind, self.id) = (kind, id) }

        init?(_ element: XMLElement) {
            let name = element.name
            guard name.hasSuffix("Start") || name.hasSuffix("End") else { return nil }
            self.init(kind: name.dropLast(name.hasSuffix("Start") ? 5 : 3), id: element["w:id"])
        }

        /// Comments have a plan of their own.
        var isComment: Bool { kind == "w:commentRange" }
    }

    /// Without what began and ended in the deleted text. All of its text is gone, so Word would remove it, too.
    /// - Parameters:
    ///   - anchors: those of the deleted text, in the order of the file.
    ///   - half: which half of a field makes it empty when it stands right beside the deleted text.
    ///   - neighbours: what stands right beside the deleted text.
    static func left(
        of anchors: [WordSources.Anchor], meeting half: String, in neighbours: [WordSources.Anchor]
    ) -> [WordSources.Anchor] {
        let names = anchors.compactMap { Name($0.element) }
        let counts = Dictionary(names.map { ($0, 1) }, uniquingKeysWith: +)
        let beside = Set(neighbours.compactMap { Name($0.element) }.filter { !$0.isComment })
        let open = openCodes(neighbours)
        let isEmpty = neighbours.enumerated().contains { index, anchor in
            open.contains(index) && anchor.element.elements.contains { $0["w:fldCharType"] == half }
        }
        let codes = isEmpty ? [] : openCodes(anchors)
        return anchors.enumerated().filter { index, anchor in
            if let name = Name(anchor.element) { return counts[name] == 1 && !beside.contains(name) }
            if let mark = anchor.element.first("w:commentReference") {
                return counts[Name(kind: "w:commentRange", id: mark["w:id"])] == 1
            }
            return codes.contains(index)
        }.map(\.element)
    }

    /// The places of all codes that are no part of a complete field.
    private static func openCodes(_ anchors: [WordSources.Anchor]) -> Set<Int> {
        var open: [[Int]] = [], loose: Set<Int> = []
        for (index, anchor) in anchors.enumerated() {
            for code in anchor.element.elements where code.name == "w:fldChar" || code.name == "w:instrText" {
                switch code["w:fldCharType"] {
                case "begin": open.append([index])
                case "end": if open.popLast() == nil { loose.insert(index) }
                default: if open.isEmpty { loose.insert(index) } else { open[open.count - 1].append(index) }
                }
            }
        }
        return loose.union(open.joined())
    }
}
