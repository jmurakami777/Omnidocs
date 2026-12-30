import Foundation

/// A path from an archive that is proven to stay inside the target folder.
public struct EntryPath: Equatable, Hashable, Sendable {
    public static let maximumComponentLength = 255
    /// Deeper folders are a trap for programs that walk through them, not something people make.
    public static let maximumDepth = 100

    public let components: [String]

    public var string: String { components.joined(separator: "/") }

    public init(_ raw: String) throws(ArchiveError) {
        // Work on single code points: "/" followed by a combining mark is one Swift
        // character that is not equal to "/", but the file system still sees a slash.
        let scalars = raw.unicodeScalars
        let separators: Set<Unicode.Scalar> = ["/", "\\"]

        guard let first = scalars.first, !separators.contains(first), !scalars.contains("\0") else {
            throw .unsafePath(raw)
        }

        var components: [String] = []
        for part in scalars.split(whereSeparator: separators.contains) {
            let component = String(part).precomposedStringWithCanonicalMapping
            if component == "." { continue }
            guard component != "..", component.utf8.count <= Self.maximumComponentLength else {
                throw .unsafePath(raw)
            }
            components.append(component)
        }

        guard let top = components.first, !Self.isDriveLetter(top), components.count <= Self.maximumDepth else {
            throw .unsafePath(raw)
        }
        self.components = components
    }

    public func appending(_ name: String) throws(ArchiveError) -> EntryPath {
        try EntryPath(string + "/" + name)
    }

    /// "report.txt" becomes "report 2.txt", so that two files with the same name can stand side by side.
    public static func numbered(_ name: String, _ number: Int) -> String {
        let ending = " \(number)"
        // A leading dot makes a file hidden. It does not start an extension.
        let dot = name.dropFirst().lastIndex(of: ".") ?? name.endIndex
        let fileExtension = name[dot...].utf8.count <= 20 ? name[dot...] : ""
        var base = name.dropLast(fileExtension.count)
        while base.utf8.count + ending.utf8.count + fileExtension.utf8.count > maximumComponentLength {
            base = base.dropLast()
        }
        return base + ending + fileExtension
    }

    public func url(in folder: URL) -> URL {
        components.reduce(folder) { $0.appendingPathComponent($1) }
    }

    private static func isDriveLetter(_ component: String) -> Bool {
        let scalars = Array(component.unicodeScalars.prefix(2))
        return scalars.count == 2 && scalars[1] == ":" && scalars[0].properties.isAlphabetic && scalars[0].isASCII
    }
}
