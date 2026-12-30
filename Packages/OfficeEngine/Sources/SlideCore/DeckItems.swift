#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// Changing what is on a slide.
extension Deck {
    public enum Order: Hashable, Sendable { case front, forward, backward, back }

    public enum NewItem: Hashable, Sendable {
        case text
        /// One of `Deck.shapes`.
        case shape(String)
        case line(isArrow: Bool)
    }

    /// The shapes that can be added.
    public static let shapes = ShapePresets.forNew

    /// The outline of a shape, for a button.
    public static func outline(of shape: String, size: CGSize) -> [SlidePath] {
        ShapeGeometry(preset: shape, [:], size: size).paths
    }

    mutating func changeTree(of slide: Int, _ change: (XMLElement) -> XMLElement) {
        guard let index = index(of: slide), let tree = slides[index].xml.at("p:cSld", "p:spTree") else { return }
        let new = change(tree)
        guard new != tree else { return }
        slides[index].xml = slides[index].xml.changing("p:cSld") { $0.setting(new) }
    }

    mutating func changeShape(_ item: Int, on slide: Int, _ change: (XMLElement) -> XMLElement) {
        changeTree(of: slide) { ShapeTree.changing($0, item) { [change($0)] } }
    }

    private func nextNumber(on slide: Int) -> Int {
        let tree = index(of: slide).flatMap { slides[$0].xml.at("p:cSld", "p:spTree") }
        return FileNumber.next(after: tree.map(ShapeTree.numbers) ?? [], from: 2)
    }

    // MARK: New things

    /// - Returns: the number of the new item, which lies in front of all others.
    @discardableResult
    public mutating func add(_ kind: NewItem, frame: SlideFrame, to slide: Int) -> Int {
        let number = nextNumber(on: slide)
        append([NewShapes.shape(kind, number, frame)], to: slide)
        return number
    }

    /// - Parameter fileExtension: such as "png".
    @discardableResult
    public mutating func addPicture(
        _ data: Data, _ fileExtension: String, explanation: String = "", frame: SlideFrame, to slide: Int
    ) -> Int? {
        guard let index = index(of: slide) else { return nil }
        let number = nextNumber(on: slide)
        let link = slides[index].relationships.add("image", to: addMedia(data, fileExtension))
        append([NewShapes.picture(link, number, frame, explanation)], to: slide)
        return number
    }

    mutating func addMedia(_ data: Data, _ fileExtension: String) -> PartName {
        let ending = fileExtension.lowercased(), part = package.freeName(main.folder + "media/image", ending)
        package.setType(["jpg": "image/jpeg", "svg": "image/svg+xml"][ending] ?? "image/" + ending, forEnding: ending)
        package.set(data, for: part)
        return part
    }

    private mutating func append(_ shapes: [XMLElement], to slide: Int) {
        changeTree(of: slide) { tree in
            var tree = tree
            // The list of extensions stays at the end.
            let isLast = if case .element(let last)? = tree.children.last { last.name == "p:extLst" } else { false }
            tree.children.insert(contentsOf: shapes.map(XMLNode.element), at: tree.children.count - (isLast ? 1 : 0))
            return tree
        }
    }

    /// Copies a little to the right and below.
    /// - Returns: the numbers of the copies.
    @discardableResult
    public mutating func duplicate(_ items: [Int], on slide: Int) -> [Int] {
        guard let scene = scene(of: slide), let index = index(of: slide),
            let tree = slides[index].xml.at("p:cSld", "p:spTree") else { return [] }
        var next = nextNumber(on: slide), copies: [Int] = []
        for item in scene.items where items.contains(item.id) {
            guard let shape = ShapeTree.shape(item.id, in: tree), item.content.canBeCopied else { continue }
            copies.append(next)
            append([Self.free(ShapeNumbers.renewed(shape, &next), item)], to: slide)
            var frame = item.frame
            (frame.x, frame.y) = (frame.x + 14, frame.y + 14)
            setFrame(frame, of: copies[copies.count - 1], on: slide)
        }
        return copies
    }

    /// A slide has one title. The copy of a placeholder is an ordinary text with the same words.
    private static func free(_ shape: XMLElement, _ item: SlideItem) -> XMLElement {
        guard item.placeholder != nil, shape.name == "p:sp" else { return shape }
        return shape.changing("p:nvSpPr") { names in
            names.setting(XMLElement("p:nvPr")).changing("p:cNvSpPr") { _ in XMLElement("p:cNvSpPr", ["txBox": "1"]) }
        }
    }

    public mutating func delete(_ items: [Int], on slide: Int) {
        for item in items {
            guard let index = index(of: slide), let tree = slides[index].xml.at("p:cSld", "p:spTree"),
                let shape = ShapeTree.shape(item, in: tree) else { continue }
            let gone = ShapeTree.numbers(in: shape)
            changeTree(of: slide) { Self.withoutPairs(ShapeTree.changing($0, item) { _ in [] }) }
            for number in gone { slides[index].xml = SlideTiming.without(shape: number, slides[index].xml) }
        }
    }

    /// Pairs of a new and an old shape with nothing in them.
    private static func withoutPairs(_ xml: XMLElement) -> XMLElement {
        var copy = xml
        copy.children = xml.children.compactMap { node in
            guard case .element(let child) = node else { return node }
            if child.name == "mc:AlternateContent" {
                return child.elements.allSatisfy(\.elements.isEmpty) ? nil : node
            }
            guard child.name == "p:grpSp" else { return node }
            let group = withoutPairs(child)
            // A group without shapes is an error.
            return group.elements.contains { ShapeTree.shapes.contains($0.name) || $0.name.hasPrefix("mc:") }
                ? .element(group) : nil
        }
        return copy
    }

    // MARK: Place

    public mutating func setFrame(_ frame: SlideFrame, of item: Int, on slide: Int) {
        guard let old = scene(of: slide)?.item(item)?.frame else { return }
        changeShape(item, on: slide) { FrameWriter.write(frame, to: $0, old: old) }
    }

    /// Only what lies directly on the slide, not in a group.
    public mutating func move(_ item: Int, _ order: Order, on slide: Int) {
        changeTree(of: slide) { tree in
            var nodes = tree.children
            let places = nodes.indices.filter { index in
                guard case .element(let child) = nodes[index] else { return false }
                return ShapeTree.shapes.contains(child.name) || child.name == "mc:AlternateContent"
            }
            let found = places.firstIndex { index in
                if case .element(let child) = nodes[index] { ShapeTree.holds(child, item) } else { false }
            }
            guard let found else { return tree }
            let target = switch order {
            case .front: places.count - 1
            case .forward: min(found + 1, places.count - 1)
            case .backward: max(found - 1, 0)
            case .back: 0
            }
            let node = nodes.remove(at: places[found])
            nodes.insert(node, at: places[target])
            var copy = tree
            copy.children = nodes
            return copy
        }
    }

    /// The shapes of a group stay where they are, each for itself.
    /// - Returns: their numbers.
    @discardableResult
    public mutating func ungroup(_ item: Int, on slide: Int) -> [Int] {
        guard let group = scene(of: slide)?.items.first(where: { $0.id == item }), !group.children.isEmpty else {
            return []
        }
        let children = group.children
        guard let index = index(of: slide), let tree = slides[index].xml.at("p:cSld", "p:spTree"),
            let shape = ShapeTree.shape(item, in: tree), shape.name == "p:grpSp" else { return [] }
        changeShape(item, on: slide) { shape in
            children.reduce(shape) { shape, child in
                ShapeTree.changing(shape, child.id) { [FrameWriter.write(child.frame, to: $0, old: child.frame)] }
            }
        }
        let fill = shape.first("p:grpSpPr")?.elements.first { $0.name.hasSuffix("Fill") }
        changeTree(of: slide) { tree in
            ShapeTree.changing(tree, item) { group in
                group.elements.filter { ShapeTree.shapes.contains($0.name) || $0.name.hasPrefix("mc:") }
                    .map { Self.withFill(of: fill, $0) }
            }
        }
        for index in slides.indices where slides[index].id == slide {
            slides[index].xml = SlideTiming.without(shape: item, slides[index].xml)
        }
        return children.map(\.id)
    }

    /// Shapes that take their color from the group need one of their own.
    private static func withFill(of group: XMLElement?, _ shape: XMLElement) -> XMLElement {
        guard shape.at("p:spPr", "a:grpFill") != nil else { return shape }
        return shape.changing("p:spPr") { look in
            var look = look
            look.children = look.children.map { node in
                guard case .element(let child) = node, child.name == "a:grpFill" else { return node }
                return .element(group ?? XMLElement("a:noFill"))
            }
            return look
        }
    }
}

extension SlideItem.Content {
    /// A chart needs its own data, and a copy of SmartArt its own model.
    public var canBeCopied: Bool {
        switch self {
        case .shape, .picture, .table: true
        case .group(let items): items.allSatisfy(\.content.canBeCopied)
        case .chart, .other: false
        }
    }
}
