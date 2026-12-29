import Foundation

public enum StorageError: Error, Equatable, Sendable {
    case notFound(String)
    case invalidName
    case nameTooLong
    case nameTaken(String)
    case movesIntoItself(String)
    case noAccess(String)
    case noSpace
    /// A copy that lacks something, so the original must stay.
    case incomplete(String)
    /// Another app saved something while the file was moved, so the original must stay.
    case changed(String)
    /// Another app or device saved the file after it was opened here.
    case savedElsewhere(String)
    case tagsUnavailable
    case searchUnavailable
    case failed(String)

    /// Turns an error of the system into one of ours. `name` is the file the user was working with.
    public init(_ error: any Error, name: String? = nil) {
        if let error = error as? StorageError {
            self = error
            return
        }
        let error = error as? CocoaError
        let name = name ?? error?.filePath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "This file"
        self = switch error?.code {
        case .fileNoSuchFile, .fileReadNoSuchFile: .notFound(name)
        case .fileWriteFileExists: .nameTaken(name)
        case .fileReadNoPermission, .fileWriteNoPermission: .noAccess(name)
        case .fileWriteOutOfSpace: .noSpace
        default: .failed(name)
        }
    }
}

extension StorageError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notFound(let name): "\"\(name)\" is no longer there."
        case .invalidName: "A name cannot be empty, start with a dot, or contain \"/\" or \":\"."
        case .nameTooLong: "This name is too long."
        case .nameTaken(let name): "There is already an item called \"\(name)\" here."
        case .movesIntoItself(let name): "\"\(name)\" cannot be moved into itself."
        case .noAccess(let name): "OmniDocs has no access to \"\(name)\"."
        case .noSpace: "There is not enough free space."
        case .incomplete(let name): "\"\(name)\" could not be copied completely. Parts of it may still be in the cloud."
        case .changed(let name): "\"\(name)\" was changed while it was moved. The original is still there."
        case .savedElsewhere(let name): "\"\(name)\" was changed by another app or device since you opened it."
        case .tagsUnavailable: "Tags and favourites could not be read or saved."
        case .searchUnavailable: "The text of your files cannot be searched at the moment."
        case .failed(let name): "This did not work with \"\(name)\"."
        }
    }
}
