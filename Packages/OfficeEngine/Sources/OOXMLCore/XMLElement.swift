import Foundation

/// One element with everything inside, in the order of the file. What OmniDocs does not know stays in it and is
/// written back.
public struct XMLElement: Hashable, Sendable {
    public var name: String
    public var attributes: [XMLAttribute]
    public var children: [XMLNode]

    public init(_ name: String, _ attributes: [XMLAttribute] = [], _ children: [XMLNode] = []) {
        self.name = name
        self.attributes = attributes
        self.children = children
    }

    /// For elements that contain only elements.
    public init(_ name: String, _ attributes: KeyValuePairs<String, String?>, _ children: [XMLElement] = []) {
        self.name = name
        self.attributes = attributes.compactMap { name, value in value.map { XMLAttribute(name, $0) } }
        self.children = children.map(XMLNode.element)
    }
}

public enum XMLNode: Hashable, Sendable {
    case element(XMLElement)
    case text(String)
    /// A comment or an instruction, as it is written.
    case other(String)
}

// MARK: Reading

extension XMLElement {
    /// Reads a complete file.
    public init(_ data: Data) throws(XMLError) { try self.init(data, most: XMLScanner.mostParts) }

    /// - Parameter most: elements and attributes.
    init(_ data: Data, most: Int) throws(XMLError) {
        var scanner = XMLScanner(data)
        var open: [XMLElement] = [], room = most
        while let token = try scanner.next() {
            switch token {
            case .start(let name, let attributes, let isEmpty):
                room -= attributes.count + 1
                guard room >= 0 else { throw .tooLarge }
                let element = XMLElement(name, attributes, [])
                if !isEmpty {
                    open.append(element)
                } else if open.isEmpty {
                    self = element
                    try Self.expectEnd(&scanner)
                    return
                } else {
                    open[open.count - 1].children.append(.element(element))
                }
            case .end:
                guard let element = open.popLast() else { throw .damaged(at: 0) }
                if open.isEmpty {
                    self = element
                    try Self.expectEnd(&scanner)
                    return
                }
                open[open.count - 1].children.append(.element(element))
            case .text(let text):
                if !open.isEmpty { open[open.count - 1].children.append(.text(text)) }
            case .other(let text):
                if !open.isEmpty { open[open.count - 1].children.append(.other(text)) }
            }
        }
        throw .damaged(at: data.count)
    }

    /// Reads one element out of a large file, of which the first tag has already been read.
    public init(rest scanner: inout XMLScanner, name: String, _ attributes: [XMLAttribute]) throws(XMLError) {
        var open = [XMLElement(name, attributes, [])], room = XMLScanner.mostParts
        while let token = try scanner.next() {
            switch token {
            case .start(let name, let attributes, let isEmpty):
                room -= attributes.count + 1
                guard room >= 0 else { throw .tooLarge }
                let element = XMLElement(name, attributes, [])
                if isEmpty { open[open.count - 1].children.append(.element(element)) } else { open.append(element) }
            case .end:
                let element = open.removeLast()
                if open.isEmpty {
                    self = element
                    return
                }
                open[open.count - 1].children.append(.element(element))
            case .text(let text): open[open.count - 1].children.append(.text(text))
            case .other(let text): open[open.count - 1].children.append(.other(text))
            }
        }
        throw .damaged(at: 0)
    }

    private static func expectEnd(_ scanner: inout XMLScanner) throws(XMLError) {
        if try scanner.next() != nil { throw .damaged(at: 0) }
    }

    public subscript(attribute: String) -> String? {
        get { attributes.first { $0.name == attribute }?.value }
        set {
            guard let index = attributes.firstIndex(where: { $0.name == attribute }) else {
                if let newValue { attributes.append(XMLAttribute(attribute, newValue)) }
                return
            }
            if let newValue {
                attributes[index] = XMLAttribute(attribute, newValue)
            } else {
                attributes.remove(at: index)
            }
        }
    }

    public var elements: [XMLElement] {
        children.compactMap { if case .element(let element) = $0 { element } else { nil } }
    }

    public func first(_ name: String) -> XMLElement? {
        for case .element(let element) in children where element.name == name { return element }
        return nil
    }

    public func all(_ name: String) -> [XMLElement] {
        elements.filter { $0.name == name }
    }

    /// Follows one name after the other.
    public func at(_ path: String...) -> XMLElement? {
        path.reduce(self) { $0?.first($1) }
    }

    /// Whether something is switched on. Office leaves out the value when it is, and the element when nobody has
    /// decided.
    public func flag(_ name: String, attribute: String) -> Bool? {
        first(name).map { !["0", "false", "off", "none"].contains($0[attribute] ?? "") }
    }

    /// The text directly in this element.
    public var text: String {
        children.reduce(into: "") { if case .text(let text) = $1 { $0 += text } }
    }

    /// Every element with this name, on all levels, from top to bottom.
    public func descendants(_ name: String) -> [XMLElement] {
        elements.flatMap { ($0.name == name ? [$0] : []) + $0.descendants(name) }
    }
}

// MARK: Changing

extension XMLElement {
    /// The same element with another child, in the place of the first one with its name, or where `order` wants it.
    /// The schemas of Office fix the order of many children, and Word refuses files that ignore it.
    public func setting(_ child: XMLElement, order: [String] = []) -> XMLElement {
        var copy = self
        if let index = index(of: child.name) {
            copy.children[index] = .element(child)
            return copy
        }
        copy.children.insert(.element(child), at: place(for: child.name, in: order))
        return copy
    }

    public func removing(_ name: String) -> XMLElement {
        var copy = self
        copy.children.removeAll { if case .element(let element) = $0 { element.name == name } else { false } }
        return copy
    }

    /// Changes the first child with this name, or a new one. Nil removes it.
    public func changing(
        _ name: String, order: [String] = [], _ change: (XMLElement) -> XMLElement?
    ) -> XMLElement {
        change(first(name) ?? XMLElement(name)).map { setting($0, order: order) } ?? removing(name)
    }

    private func index(of name: String) -> Int? {
        children.firstIndex { if case .element(let element) = $0 { element.name == name } else { false } }
    }

    /// In front of the first element that has to come later.
    private func place(for name: String, in order: [String]) -> Int {
        guard let rank = order.firstIndex(of: name) else { return children.count }
        let later = Set(order[(rank + 1)...])
        return children.firstIndex {
            if case .element(let element) = $0 { later.contains(element.name) } else { false }
        } ?? children.count
    }
}

// MARK: Writing

extension XMLElement {
    /// A complete file.
    public var data: Data {
        var writer = XMLWriter()
        writer.add(self)
        return writer.data
    }
}

/// Writes XML piece by piece. For large tables.
public struct XMLWriter {
    private var bytes = Array("<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n".utf8)

    public init() {}

    public var data: Data { Data(bytes) }

    public mutating func start(_ name: String, _ attributes: [XMLAttribute] = [], isEmpty: Bool = false) {
        bytes.append(UInt8(ascii: "<"))
        bytes += name.utf8
        for attribute in attributes {
            bytes.append(UInt8(ascii: " "))
            bytes += attribute.name.utf8
            bytes += "=\"".utf8
            add(attribute.value, inAttribute: true)
            bytes.append(UInt8(ascii: "\""))
        }
        bytes += (isEmpty ? "/>" : ">").utf8
    }

    public mutating func end(_ name: String) {
        bytes += "</".utf8
        bytes += name.utf8
        bytes.append(UInt8(ascii: ">"))
    }

    public mutating func text(_ text: String) { add(text, inAttribute: false) }

    public mutating func add(_ element: XMLElement) {
        start(element.name, element.attributes, isEmpty: element.children.isEmpty)
        if element.children.isEmpty { return }
        for child in element.children {
            switch child {
            case .element(let element): add(element)
            case .text(let text): self.text(text)
            case .other(let text): bytes += text.utf8
            }
        }
        end(element.name)
    }

    private mutating func add(_ text: String, inAttribute: Bool) {
        // Two values that are no characters and do not exist in XML either.
        let isClean = !text.unicodeScalars.contains { $0.value == 0xFFFE || $0.value == 0xFFFF }
        let text = isClean ? text : String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0.value != 0xFFFE && $0.value != 0xFFFF
        }))
        for byte in text.utf8 {
            switch byte {
            case UInt8(ascii: "&"): bytes += "&amp;".utf8
            case UInt8(ascii: "<"): bytes += "&lt;".utf8
            case UInt8(ascii: ">"): bytes += "&gt;".utf8
            case UInt8(ascii: "\"") where inAttribute: bytes += "&quot;".utf8
            case 0x0D: bytes += "&#13;".utf8
            case 0x0A where inAttribute: bytes += "&#10;".utf8
            case 0x09 where inAttribute: bytes += "&#9;".utf8
            // Other control characters do not exist in XML 1.0, and Office refuses a file that contains them.
            case 0..<0x20 where byte != 0x0A && byte != 0x09: break
            default: bytes.append(byte)
            }
        }
    }
}
