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
        if node.isFolder {
            path.append(.archive(archive, folder: node.id))
            return
        }
        await attempt {
            let copy = try await archive.copy([node])
            guard let file = copy.items.first else { return }
            guard ArchiveFormat.canOpen(fileExtension: file.pathExtension) else { return show(copy, file) }
            path.append(.archive(ArchiveModel(name: node.name, file: nil, context: archives) {
                withExtendedLifetime(copy) { file }
            }, folder: nil))
        }
    }

    /// The folder of a file. Nil if iOS gave access to the file only.
    func folder(around file: FilePath?) -> FilePath? {
        file.flatMap { isInOpenFolder($0) ? $0.parent : nil }
    }

    /// `nodes` belong to one folder of the archive. Nil means everything.
    func extract(_ nodes: [ArchiveTree.Node]?, from archive: ArchiveModel, to folder: FilePath) async {
        await attempt {
            if archive.state != .open { try await archive.open() }
            let files = try await archive.extract(nodes, to: folder)
            guard let first = files.first else { return }
            let message = files.count == 1 ? "\"\(first.name)\" is ready" : "\(files.count) items are ready"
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
