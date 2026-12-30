/// What a part refers to: pictures, styles, links.
public struct Relationships: Equatable, Sendable {
    public struct Relationship: Equatable, Identifiable, Sendable {
        /// The name that the part uses, such as "rId4".
        public let id: String
        public let type: String
        /// As it is written.
        public let target: String
        /// Outside the file, such as a web page.
        public let isExternal: Bool
        /// The part inside the file. Nil for something outside.
        public let part: PartName?

        /// The last word of the type. Files in the strict format write the rest differently.
        public var kind: Substring { type.split(separator: "/").last ?? "" }
    }

    public private(set) var all: [Relationship]
    private let owner: PartName?

    /// - Parameter owner: the part that refers to something. Nil stands for the file as a whole.
    public init(of owner: PartName?) {
        self.owner = owner
        all = []
    }

    init(_ xml: XMLElement, of owner: PartName?) {
        self.owner = owner
        all = xml.all("Relationship").compactMap { element in
            guard let id = element["Id"], let type = element["Type"], let target = element["Target"] else { return nil }
            return Self.relationship(
                id: id, type: type, target: target, isExternal: element["TargetMode"] == "External", owner: owner
            )
        }
    }

    private static func relationship(
        id: String, type: String, target: String, isExternal: Bool, owner: PartName?
    ) -> Relationship {
        // "document.xml#here" means a place inside.
        let path = target.split(separator: "#", omittingEmptySubsequences: false).first.map(String.init) ?? target
        let part = (owner ?? PartName("/")).resolving(path)
        return Relationship(
            id: id, type: type, target: target, isExternal: isExternal, part: isExternal ? nil : part
        )
    }

    public subscript(id: String) -> Relationship? { all.first { $0.id == id } }

    /// - Parameter kind: the last word of the type, such as "image".
    public func first(_ kind: String) -> Relationship? { all.first { $0.kind == kind } }

    public func all(_ kind: String) -> [Relationship] { all.filter { $0.kind == kind } }

    /// Adds a reference to a part and returns its name. The same reference is not added twice.
    public mutating func add(_ kind: String, to part: PartName) -> String {
        if let known = all.first(where: { $0.kind == kind && $0.part == part }) { return known.id }
        return add(kind, target: owner?.reference(to: part) ?? String(part.path.dropFirst()), isExternal: false)
    }

    /// Adds a reference to something outside and returns its name.
    public mutating func add(_ kind: String, toLink link: String) -> String {
        if let known = all.first(where: { $0.kind == kind && $0.isExternal && $0.target == link }) { return known.id }
        return add(kind, target: link, isExternal: true)
    }

    private mutating func add(_ kind: String, target: String, isExternal: Bool) -> String {
        let known = Set(all.map(\.id))
        var number = all.count + 1
        while known.contains("rId\(number)") { number += 1 }
        let id = "rId\(number)"
        all.append(Self.relationship(
            id: id, type: Self.start(of: all) + kind, target: target, isExternal: isExternal, owner: owner
        ))
        return id
    }

    /// The beginning of the type, as the rest of the file writes it.
    private static func start(of all: [Relationship]) -> String {
        let strict = "http://purl.oclc.org/ooxml/officeDocument/relationships/"
        let isStrict = all.contains { $0.type.hasPrefix(strict) }
        return isStrict ? strict : "http://schemas.openxmlformats.org/officeDocument/2006/relationships/"
    }

    public mutating func remove(_ id: String) { all.removeAll { $0.id == id } }

    /// The same names for a copy of the part.
    /// - Parameter place: where a reference leads now. Nil leaves it out.
    public func copied(
        for owner: PartName, _ place: (Relationship) throws(OfficeError) -> PartName?
    ) throws(OfficeError) -> Relationships {
        var copy = Relationships(of: owner)
        for link in all {
            var target = link.target
            if !link.isExternal, link.part != nil {
                guard let part = try place(link) else { continue }
                target = owner.reference(to: part)
            }
            copy.all.append(Self.relationship(
                id: link.id, type: link.type, target: target, isExternal: link.isExternal, owner: owner
            ))
        }
        return copy
    }

    var xml: XMLElement {
        XMLElement(
            "Relationships", ["xmlns": "http://schemas.openxmlformats.org/package/2006/relationships"],
            all.map {
                XMLElement("Relationship", [
                    "Id": $0.id, "Type": $0.type, "Target": $0.target, "TargetMode": $0.isExternal ? "External" : nil,
                ])
            }
        )
    }
}
