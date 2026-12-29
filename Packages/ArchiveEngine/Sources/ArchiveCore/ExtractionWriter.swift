import Foundation

/// Writes the content of an archive into an empty folder that nobody else uses, and nowhere else.
///
/// It creates every folder and file itself and never a link, so no path can lead out of the folder.
/// Nothing is overwritten: a second file with the same name gets a number.
public final class ExtractionWriter {
    private struct Place: Hashable {
        let folder: URL
        let name: String
    }

    private let root: URL
    private var folders: [[String]: URL] = [:]
    private var lastNumber: [Place: Int] = [:]

    public init(folder: URL) {
        root = folder
    }

    @discardableResult
    public func createFolder(_ path: EntryPath) throws -> URL {
        try folder(path.components)
    }

    /// `fill` passes the content on in pieces. It fails when more arrives than the archive announced.
    public func writeFile(
        _ path: EntryPath, size: Int64, modified: Date?,
        fill: ((UnsafeRawBufferPointer) throws -> Void) throws -> Void
    ) throws {
        let folder = try folder(path.components.dropLast())
        let (url, descriptor) = try createNew(path.components[path.components.count - 1], in: folder) { url in
            let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
            return descriptor < 0 ? nil : descriptor
        }
        var isComplete = false
        defer {
            close(descriptor)
            if !isComplete { try? FileManager.default.removeItem(at: url) }
        }
        var written: Int64 = 0
        try fill { chunk in
            written += Int64(chunk.count)
            guard written <= size else { throw ArchiveError.damaged }
            try Self.write(chunk, to: descriptor)
        }
        guard written == size else { throw ArchiveError.damaged }
        isComplete = true
        // A wrong date is no reason to lose the file.
        guard let modified else { return }
        try? FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
    }

    private func folder(_ components: some Collection<String>) throws -> URL {
        guard let name = components.last.map({ $0 }) else { return root }
        let key = Array(components)
        if let known = folders[key] { return known }
        let parent = try folder(Array(components.dropLast()))
        let (url, _) = try createNew(name, in: parent) { mkdir($0.path, 0o755) == 0 ? true : nil }
        folders[key] = url
        return url
    }

    /// Tries the name, then the name with a number. `create` returns nil and sets `errno` when it fails.
    private func createNew<Value>(_ name: String, in folder: URL, _ create: (URL) -> Value?) throws -> (URL, Value) {
        let place = Place(folder: folder, name: name)
        var number = lastNumber[place, default: 0]
        while true {
            try Task.checkCancellation()
            number += 1
            let url = folder.appendingPathComponent(number == 1 ? name : Self.numbered(name, number))
            if let value = create(url) {
                lastNumber[place] = number
                return (url, value)
            }
            guard errno == EEXIST else { throw Self.error(errno, name) }
        }
    }

    private static func numbered(_ name: String, _ number: Int) -> String {
        let ending = " \(number)"
        // A leading dot makes a file hidden. It does not start an extension.
        let dot = name.dropFirst().lastIndex(of: ".") ?? name.endIndex
        let fileExtension = name[dot...].utf8.count <= 20 ? name[dot...] : ""
        var base = name.dropLast(fileExtension.count)
        while base.utf8.count + ending.utf8.count + fileExtension.utf8.count > EntryPath.maximumComponentLength {
            base = base.dropLast()
        }
        return base + ending + fileExtension
    }

    private static func write(_ chunk: UnsafeRawBufferPointer, to descriptor: Int32) throws {
        var rest = chunk
        while !rest.isEmpty {
            #if canImport(Darwin)
            let count = Darwin.write(descriptor, rest.baseAddress, rest.count)
            #else
            let count = Glibc.write(descriptor, rest.baseAddress, rest.count)
            #endif
            if count < 0 {
                if errno == EINTR { continue }
                throw error(errno, "")
            }
            rest = UnsafeRawBufferPointer(rebasing: rest.dropFirst(count))
        }
    }

    private static func error(_ code: Int32, _ name: String) -> ArchiveError {
        switch code {
        case ENOSPC, EDQUOT: .noSpace
        case ENAMETOOLONG: .unsafePath(name)
        default: .cannotWrite
        }
    }
}
