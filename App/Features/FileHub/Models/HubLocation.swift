import ArchiveCore
import StorageCore

/// A screen of the file hub, in the sidebar or further in.
enum HubLocation: Hashable, Sendable {
    case folder(FilePath)
    case collection(FileCollection)
    case trash
    /// A web page. Everything else works without the internet.
    case microsoftForms
    /// A folder inside an archive, or its top level.
    case archive(ArchiveModel, folder: ArchiveTree.Node.ID?)

    static let files = HubLocation.folder(FilePath())
}
