import StorageCore

/// A screen of the file hub, in the sidebar or further in.
enum HubLocation: Hashable, Sendable {
    case folder(FilePath)
    case collection(FileCollection)
    case trash

    static let files = HubLocation.folder(FilePath())
}
