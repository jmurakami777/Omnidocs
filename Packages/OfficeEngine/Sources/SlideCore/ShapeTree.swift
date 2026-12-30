import OOXMLCore

/// Finds and changes shapes by their numbers.
enum ShapeTree {
    private static let containers: Set = ["p:spTree", "p:grpSp", "mc:AlternateContent", "mc:Choice", "mc:Fallback"]
    static let shapes: Set = ["p:sp", "p:cxnSp", "p:pic", "p:grpSp", "p:graphicFrame", "p:contentPart"]

    static func details(_ shape: XMLElement) -> XMLElement? {
        shape.elements.first { $0.name.hasPrefix("p:nv") }?.first("p:cNvPr")
    }

    static func id(_ shape: XMLElement) -> Int? { details(shape)?["id"].flatMap { Int($0) } }

    /// The shape itself, or the pair of a new and an old shape that belong together.
    static func holds(_ xml: XMLElement, _ id: Int) -> Bool {
        if xml.name == "mc:AlternateContent" { return holds(ItemReader.chosen(xml), id) }
        return shapes.contains(xml.name) && self.id(xml) == id
    }

    /// - Parameter change: gives what stands in the place of the shape. It also gets the other half of a pair.
    static func changing(_ tree: XMLElement, _ id: Int, _ change: (XMLElement) -> [XMLElement]) -> XMLElement {
        guard containers.contains(tree.name) else { return tree }
        var copy = tree
        copy.children = tree.children.flatMap { node -> [XMLNode] in
            guard case .element(let child) = node else { return [node] }
            if shapes.contains(child.name), self.id(child) == id { return change(child).map(XMLNode.element) }
            return [.element(changing(child, id, change))]
        }
        return copy
    }

    static func shape(_ id: Int, in tree: XMLElement) -> XMLElement? {
        for child in tree.elements {
            let child = ItemReader.chosen(child)
            if shapes.contains(child.name), self.id(child) == id { return child }
            if child.name == "p:grpSp", let found = shape(id, in: child) { return found }
        }
        return nil
    }

    /// All numbers that are in use.
    static func numbers(in tree: XMLElement) -> [Int] {
        let own = shapes.contains(tree.name) || tree.name == "p:spTree" ? [id(tree)].compactMap(\.self) : []
        return tree.elements.reduce(into: own) { $0 += numbers(in: $1) }
    }

    /// The same shape with a new number.
    static func numbered(_ shape: XMLElement, _ number: Int, name: String? = nil) -> XMLElement {
        var copy = shape
        copy.children = shape.children.map { node in
            guard case .element(let child) = node, child.name.hasPrefix("p:nv") else { return node }
            return .element(child.changing("p:cNvPr") { details in
                var details = details
                details["id"] = String(number)
                if let name { details["name"] = name }
                return details
            })
        }
        return copy
    }
}

/// Some programs give two shapes the same number. Then nobody knows which one is meant.
enum ShapeNumbers {
    static func unique(_ slide: XMLElement) -> XMLElement {
        guard let tree = slide.at("p:cSld", "p:spTree") else { return slide }
        var used: Set<Int> = [], next = (ShapeTree.numbers(in: tree).max() ?? 0) + 1
        let new = unique(tree, &used, &next)
        return new == tree ? slide : slide.changing("p:cSld") { $0.setting(new) }
    }

    private static func unique(_ xml: XMLElement, _ used: inout Set<Int>, _ next: inout Int) -> XMLElement {
        var copy = xml
        if ShapeTree.shapes.contains(xml.name) || xml.name == "p:spTree" {
            if let id = ShapeTree.id(xml), used.insert(id).inserted { } else {
                copy = ShapeTree.numbered(xml, next)
                used.insert(next)
                next += 1
            }
        }
        let before = used
        for index in copy.children.indices {
            guard case .element(let child) = copy.children[index] else { continue }
            // Both halves of a pair may have the same number.
            if xml.name == "mc:AlternateContent" {
                var own = before
                copy.children[index] = .element(unique(child, &own, &next))
                used.formUnion(own)
            } else {
                copy.children[index] = .element(unique(child, &used, &next))
            }
        }
        return copy
    }

    /// New numbers for a copy of a shape and everything in it.
    static func renewed(_ shape: XMLElement, _ next: inout Int) -> XMLElement {
        var copy = shape
        if ShapeTree.shapes.contains(shape.name) {
            copy = ShapeTree.numbered(shape, next)
            next += 1
        }
        copy.children = copy.children.map { node in
            guard case .element(let child) = node else { return node }
            return .element(renewed(child, &next))
        }
        return copy
    }
}
