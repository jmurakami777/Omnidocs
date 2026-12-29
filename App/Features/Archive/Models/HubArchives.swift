import ArchiveCore
import Foundation
import StorageCore

/// Everything the file hub does with archives.
extension HubModel {
    func archive(_ file: FilePath) -> ArchiveModel {
        let library = library
        return ArchiveModel(name: file.name, file: file, context: archives) { try await library.url(for: file) }
    }

    /// Opens something inside an archive: a folder, a file, or another archive.
    func open(_ node: ArchiveTree.Node, in archive: ArchiveModel) async {
        let location = HubLocation.archive(archive, folder: node.id)
        if node.isFolder { return push(location) }
        await open(location) {
            try await archive.copy([node])
        } show: { copy in
            guard let file = copy.items.first else { return }
            guard ArchiveFormat.canOpen(fileExtension: file.pathExtension) else { return self.show(copy, file) }
            self.path.append(.archive(ArchiveModel(name: node.name, file: nil, context: self.archives) {
                withExtendedLifetime(copy) { file }
            }, folder: nil))
        }
    }

    /// The folder of a file. Nil if iOS gave access to the file only.
    func folder(around file: FilePath?) -> FilePath? {
        file.flatMap { isInOpenFolder($0) ? $0.parent : nil }
    }

    /// Brings the missing parts of an archive to the others and opens it again. The user can also choose parts
    /// that are there already.
    func add(_ parts: [URL], to archive: ArchiveModel) async {
        guard let file = archive.file else { return }
        await attempt {
            if let folder = folder(around: file) {
                try await addMissing(parts, to: folder)
                return await archive.load()
            }
            let folder = try await folder(forPartsOf: file)
            try await addMissing(parts, to: folder)
            guard let place = path.firstIndex(of: .archive(archive, folder: nil)) else { return }
            path[place] = .archive(self.archive(folder.appending(file.name)), folder: nil)
        }
    }

    /// A folder in the app for an archive of which iOS gave access to one part only. That part is in it. The
    /// folder from an earlier attempt is used again.
    private func folder(forPartsOf file: FilePath) async throws -> FilePath {
        let title = ArchiveFormat.title(of: file.name)
        for number in 1...100 {
            let folder = FilePath().appending(FileName.numbered(title, number, isFolder: true))
            guard let item = try? await library.item(at: folder), item.isFolder else { break }
            if await haveSameContent(file, folder.appending(file.name)) { return folder }
        }
        let part = try await library.url(for: file)
        let folders = try await library.create(in: FilePath()) { work in
            let folder = work.appendingPathComponent(title, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try FileManager.default.copyItem(at: part, to: folder.appendingPathComponent(file.name))
            return [folder]
        }
        guard let folder = folders.first else { throw StorageError.notFound(title) }
        return folder
    }

    /// Name and size are not enough: all archives cut into parts of the same size have those in common.
    private func haveSameContent(_ first: FilePath, _ second: FilePath) async -> Bool {
        guard let first = try? await library.url(for: first), let second = try? await library.url(for: second)
        else { return false }
        return await Self.haveSameContent(first, second)
    }

    /// Not on the main actor, because the files can be large.
    private nonisolated static func haveSameContent(_ first: URL, _ second: URL) async -> Bool {
        FileManager.default.contentsEqual(atPath: first.path, andPath: second.path)
    }

    private func addMissing(_ parts: [URL], to folder: FilePath) async throws {
        let present = Set(try await library.items(in: folder).map { $0.name.lowercased() })
        let missing = parts.filter {
            !present.contains($0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased())
        }
        if !missing.isEmpty { await add(missing, to: folder) }
    }

    /// `nodes` belong to one folder of the archive. Nil means everything.
    func extract(_ nodes: [ArchiveTree.Node]?, from archive: ArchiveModel, to folder: FilePath) async {
        await attempt {
            if archive.state != .open { try await archive.open() }
            let files = try await archive.extract(nodes, to: folder)
            guard let first = files.first else { return }
            var message = files.count == 1 ? "\"\(first.name)\" is ready" : "\(files.count) items are ready"
            // Otherwise the user would look for it in vain.
            if files.count == 1, first.name.hasPrefix(".") { message += ". Files that start with a dot are hidden." }
            notice = Notice(message: message, folder: folder)
        }
    }

    func show(_ encoding: NameEncoding, in archive: ArchiveModel) async {
        // With other names the folders can be different ones.
        if let start = path.firstIndex(of: .archive(archive, folder: nil)) { path.removeSubrange((start + 1)...) }
        await attempt { try await archive.show(encoding: encoding) }
    }

    /// Creates a ZIP file next to the first of the items.
    func compress(_ items: [FileItem], _ draft: CompressionDraft) async {
        let folder = folder(around: items.first?.path) ?? FilePath()
        let library = library, tools = archives.tools, name = draft.fileName, paths = items.map(\.path)
        await attempt {
            let list = try await jobs.run("Preparing \"\(name)\"") { _ in
                var files: [URL] = []
                for path in paths { files.append(try await library.url(for: path)) }
                return try PackingList(files)
            }
            if let free = await library.freeSpace(in: folder), list.size > free { throw ArchiveError.noSpace }
            let archive = try await jobs.run("Packing \"\(name)\"") { progress in
                try await library.create(in: folder) { work in
                    let archive = work.appendingPathComponent(name)
                    try await tools.pack(
                        list, into: archive, level: draft.level, password: draft.usedPassword, progress: progress
                    )
                    return [archive]
                }
            }
            if let archive = archive.first { notice = Notice(message: "\"\(archive.name)\" is ready", folder: folder) }
            guard !list.links.isEmpty else { return }
            let links = list.links.prefix(5).joined(separator: "\n")
            problem = Problem(title: "Links were left out", message: "They only point to other files:\n\(links)")
        }
    }
}
