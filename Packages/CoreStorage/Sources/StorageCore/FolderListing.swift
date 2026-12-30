import Foundation

/// One item on disk, as the file system describes it.
public struct FolderEntry: Equatable, Sendable {
    public let name: String
    public let isFolder: Bool
    public let size: Int64
    public let modified: Date?
    public let created: Date?
    /// The file system's own number for this item. It survives moving and renaming.
    public let number: UInt64
    /// False for a file that is still in the cloud.
    public let isDownloaded: Bool

    public init(
        name: String,
        isFolder: Bool,
        size: Int64 = 0,
        modified: Date? = nil,
        created: Date? = nil,
        number: UInt64 = 0,
        isDownloaded: Bool = true
    ) {
        self.name = name
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
        self.created = created
        self.number = number
        self.isDownloaded = isDownloaded
    }

    public var kind: FileKind {
        isFolder ? .folder : FileKind(fileExtension: FileName.split(name).fileExtension)
    }
}

/// Everything below one folder.
public struct Scan: Equatable, Sendable {
    public let files: [FilePath: FolderEntry]
    /// False when a folder could not be read. A missing file then proves nothing.
    public let isComplete: Bool

    public init(files: [FilePath: FolderEntry], isComplete: Bool = true) {
        self.files = files
        self.isComplete = isComplete
    }

    public var totalSize: Int64 { files.values.reduce(0) { $0 + $1.size } }
}

/// What an item looked like at one moment. Saving, adding or removing anything makes it different.
public struct ItemState: Equatable, Sendable {
    fileprivate let entry: FolderEntry
    fileprivate let content: Scan?
}

public enum FolderListing {
    /// Hidden files and links are left out.
    public static func entries(in folder: URL) throws -> [FolderEntry] {
        do {
            return try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .compactMap { entry(at: folder.appendingPathComponent($0)) }
        } catch {
            throw StorageError(error, name: folder.lastPathComponent)
        }
    }

    /// Nil for hidden files and links, and for a file that has just disappeared.
    public static func entry(at url: URL) -> FolderEntry? {
        describe(url) ?? describe(placeholder(for: url))
    }

    private static func describe(_ url: URL) -> FolderEntry? {
        let fileName = url.lastPathComponent
        let cloudName = nameInCloud(fileName)
        guard cloudName != nil || !fileName.hasPrefix("."),
              let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let type = attributes[.type] as? FileAttributeType,
              type == .typeRegular || type == .typeDirectory
        else { return nil }

        let isFolder = type == .typeDirectory
        return FolderEntry(
            name: cloudName ?? fileName,
            isFolder: isFolder,
            size: isFolder ? 0 : Int64(clamping: integer(attributes[.size])),
            modified: attributes[.modificationDate] as? Date,
            created: attributes[.creationDate] as? Date,
            number: integer(attributes[.systemFileNumber]),
            isDownloaded: cloudName == nil && hasContent(url)
        )
    }

    /// Everything in `folder`, on every level. `root` is where paths in its place start.
    public static func scan(_ root: URL, from folder: FilePath = FilePath()) throws(CancellationError) -> Scan {
        var files: [FilePath: FolderEntry] = [:]
        var isComplete = true
        var folders = [folder]
        while let folder = folders.popLast() {
            if Task.isCancelled { throw CancellationError() }
            guard let entries = try? entries(in: folder.url(in: root)) else {
                isComplete = false
                continue
            }
            for entry in entries {
                let path = folder.appending(entry.name)
                files[path] = entry
                if entry.isFolder { folders.append(path) }
            }
        }
        return Scan(files: files, isComplete: isComplete)
    }

    public static func state(of item: URL) throws -> ItemState {
        guard let entry = entry(at: item) else { throw StorageError.notFound(item.lastPathComponent) }
        return try ItemState(entry: entry, content: entry.isFolder ? scan(item) : nil)
    }

    /// Compares names and sizes, on every level. False when something is missing, or when only a
    /// stand-in for a file in the cloud was copied. Asked before an original is deleted.
    public static func isComplete(_ copy: URL, of original: URL) throws(CancellationError) -> Bool {
        guard let first = entry(at: original), let second = entry(at: copy), first.isFolder == second.isFolder
        else { return false }
        guard first.isFolder else { return second.isDownloaded && first.size == second.size }
        let originals = try scan(original), copies = try scan(copy)
        return originals.isComplete && copies.isComplete
            && originals.files.mapValues(\.size) == copies.files.mapValues(\.size)
            && copies.files.values.allSatisfy(\.isDownloaded)
    }

    /// False for a file that a cloud service shows although its content is not on the device.
    private static func hasContent(_ url: URL) -> Bool {
        #if canImport(Darwin)
        var status = stat()
        return lstat(url.path, &status) != 0 || status.st_flags & UInt32(SF_DATALESS) == 0
        #else
        return true
        #endif
    }

    // MARK: iCloud Drive can keep ".report.pdf.icloud" in the place of a file that is not on the device.

    private static let cloudEnding = ".icloud"

    private static func placeholder(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent)\(cloudEnding)")
    }

    private static func nameInCloud(_ fileName: String) -> String? {
        guard fileName.hasPrefix("."), fileName.hasSuffix(cloudEnding), fileName.count > cloudEnding.count + 1
        else { return nil }
        return String(fileName.dropFirst().dropLast(cloudEnding.count))
    }

    private static func integer(_ value: Any?) -> UInt64 {
        if let number = value as? NSNumber { return number.uint64Value }
        // Outside Apple systems these are plain Swift numbers.
        if let number = value as? any BinaryInteger { return UInt64(truncatingIfNeeded: number) }
        return 0
    }
}
