/// The place of one part inside an Office file, such as "/word/document.xml". Upper and lower case mean the same.
public struct PartName: Hashable, Comparable, Sendable, CustomStringConvertible {
    public let path: String
    private let key: String

    /// - Parameter path: with or without the first slash.
    public init(_ path: String) {
        let parts = path.split(separator: "/").reduce(into: [Substring]()) { parts, part in
            switch part {
            case ".": break
            case "..": _ = parts.popLast()
            default: parts.append(part)
            }
        }
        self.path = "/" + parts.joined(separator: "/")
        key = self.path.lowercased()
    }

    public var description: String { path }
    public var name: String { String(path.split(separator: "/").last ?? "") }
    public var fileExtension: String {
        name.lastIndex(of: ".").map { name[name.index(after: $0)...].lowercased() } ?? ""
    }

    /// "/word/" for "/word/document.xml".
    public var folder: String { String(path.dropLast(name.count)) }

    /// Where the file says what this part refers to.
    public var relationships: PartName { PartName(folder + "_rels/" + name + ".rels") }

    /// Follows a reference that is written in this part.
    public func resolving(_ target: String) -> PartName {
        PartName(target.hasPrefix("/") ? target : folder + target)
    }

    /// How this part refers to another one.
    public func reference(to other: PartName) -> String {
        other.path.hasPrefix(folder) ? String(other.path.dropFirst(folder.count)) : other.path
    }

    public static func == (left: PartName, right: PartName) -> Bool { left.key == right.key }
    public static func < (left: PartName, right: PartName) -> Bool { left.key < right.key }
    public func hash(into hasher: inout Hasher) { hasher.combine(key) }
}
