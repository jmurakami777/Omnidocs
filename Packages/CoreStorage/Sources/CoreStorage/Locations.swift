import Foundation
import StorageCore

/// Where files really are. One file can have two paths: the user may add a folder, and also the folder
/// around it. So anything that could delete a file compares real places on disk, not paths.
struct Locations: Sendable {
    let workspace: URL
    let places: PlaceStore

    func url(of path: FilePath) throws -> URL {
        switch path.place {
        case .workspace: path.url(in: workspace)
        case .outside(let id): try path.url(in: places.root(of: id))
        }
    }

    /// Nil for a file outside the workspace.
    func workspacePath(of file: URL) -> FilePath? {
        guard file.isSameFile(as: workspace) || file.isInside(workspace) else { return nil }
        let depth = workspace.resolvingSymlinksInPath().pathComponents.count
        return FilePath(.workspace, Array(file.resolvingSymlinksInPath().pathComponents.dropFirst(depth)))
    }

    func isSame(_ left: FilePath, _ right: FilePath) throws -> Bool {
        try left == right || url(of: left).isSameFile(as: url(of: right))
    }

    func refuseLoop(_ item: FilePath, into folder: FilePath) throws {
        let source = try url(of: item), target = try url(of: folder)
        if target.isSameFile(as: source) || target.isInside(source) {
            throw StorageError.movesIntoItself(item.name)
        }
    }

    /// The folder of an item, for work that needs more than the item itself. When the user opens a single
    /// file from outside, iOS gives access to this file only, not to its folder.
    func folder(of item: FilePath) throws -> FilePath {
        guard let folder = item.parent else { throw StorageError.invalidName }
        if try places.isFile(item.place) { throw StorageError.noAccess(item.name) }
        return folder
    }
}
