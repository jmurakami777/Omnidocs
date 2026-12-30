import OOXMLCore

/// A row or a cell with what stands around it. Templates put rows that repeat and cells to fill in into content
/// controls, and some programs put them into XML of their own.
struct TablePart {
    struct Wrapper: Sendable {
        /// The way to it, from the number of the table or the row.
        let path: [Int]
        /// With everything that was in it.
        let original: XMLElement
    }

    let element: XMLElement
    /// From the outside to the inside.
    var around: [Wrapper] = []

    private static let wrappers: Set = ["w:sdt", "w:sdtContent", "w:customXml"]

    /// - Parameters:
    ///   - name: `w:tr` or `w:tc`.
    ///   - owner: the number of the parent, which nothing else in the text has.
    static func parts(_ name: String, in parent: XMLElement, owner: Int) -> [TablePart] {
        parts(name, parent, [owner], [])
    }

    private static func parts(
        _ name: String, _ parent: XMLElement, _ path: [Int], _ around: [Wrapper]
    ) -> [TablePart] {
        var parts: [TablePart] = []
        for (index, element) in parent.elements.enumerated() {
            if element.name == name {
                parts.append(TablePart(element: element, around: around))
            } else if element.name == "w:sdt" || element.name == "w:customXml" {
                let path = path + [index], content = element.first("w:sdtContent") ?? element
                parts += self.parts(name, content, path, around + [Wrapper(path: path, original: element)])
            }
        }
        return parts
    }

    /// Beginnings and ends, such as those of bookmarks, that stand between rows or cells.
    static func marks(beside name: String, in parent: XMLElement) -> [XMLElement] {
        parent.elements.flatMap { element -> [XMLElement] in
            if element.name.hasSuffix("Start") || element.name.hasSuffix("End") { return [element] }
            return element.name != name && wrappers.contains(element.name) ? marks(beside: name, in: element) : []
        }
    }

    /// Puts neighbours back into what they had around them together.
    /// - Parameter used: what has been written already. Nothing can stand in the file twice.
    static func joined(_ parts: [TablePart], _ used: inout Set<[Int]>, level: Int = 0) -> [XMLElement] {
        var elements: [XMLElement] = [], rest = parts[...]
        while let part = rest.first {
            guard part.around.indices.contains(level) else {
                elements.append(part.element)
                rest.removeFirst()
                continue
            }
            let wrapper = part.around[level]
            let group = rest.prefix(count(with: wrapper, in: rest, level))
            rest.removeFirst(group.count)
            if used.insert(wrapper.path).inserted {
                elements.append(wrapper.original.wrapping(joined(Array(group), &used, level: level + 1)))
            } else {
                // What is further inside may only stand in this one.
                elements += group.map(\.element)
            }
        }
        return elements
    }

    /// How many at the beginning belong together. A new row between two of them does, too.
    private static func count(with wrapper: Wrapper, in parts: ArraySlice<TablePart>, _ level: Int) -> Int {
        var count = 1
        for (index, part) in parts.enumerated() where part.around.indices.contains(level) {
            guard part.around[level].path == wrapper.path else { break }
            count = index + 1
        }
        return count
    }
}

extension XMLElement {
    /// The same content control, or the same foreign XML, with something else in it.
    func wrapping(_ new: [XMLElement]) -> XMLElement {
        guard name == "w:sdt" else {
            let properties = elements.filter { $0.name == "w:customXmlPr" }
            return XMLElement(name, attributes, (properties + new).map(XMLNode.element))
        }
        let content = first("w:sdtContent") ?? XMLElement("w:sdtContent")
        if content.elements == new { return self }
        let wrapped = setting(XMLElement(content.name, content.attributes, new.map(XMLNode.element)))
        guard first("w:sdtPr") != nil else { return wrapped }
        // Word would put the words that it knows from another place in the file over those of the user, or take them
        // for the request to write something.
        return wrapped.changing("w:sdtPr") { properties in
            ["w:dataBinding", "w15:dataBinding", "w:showingPlcHdr"].reduce(properties) { $0.removing($1) }
        }
    }
}
