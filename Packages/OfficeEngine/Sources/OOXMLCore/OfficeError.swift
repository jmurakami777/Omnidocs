import Foundation

public enum OfficeError: Error, Equatable, Sendable {
    case damaged
    /// Another kind of file, whatever its name says.
    case otherFormat
    /// The format from before 2007, which has the same names without the "x".
    case oldFormat
    case passwordProtected
    case tooLarge
    case noSpace
    case cannotWrite
}

extension OfficeError {
    /// - Parameter error: of a part of the file.
    public init(_ error: XMLError) {
        self = error == .tooLarge ? .tooLarge : .damaged
    }
}

extension OfficeError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .damaged: "This file is damaged."
        case .otherFormat: "This is not the kind of file that its name promises."
        case .oldFormat: "This file has the format from before 2007. It can be viewed, but not edited."
        case .passwordProtected: "This file is protected with a password. OmniDocs cannot open protected Office files."
        case .tooLarge: "This file is too large to open on this device."
        case .noSpace: "There is not enough free space on this device."
        case .cannotWrite: "The file could not be saved."
        }
    }
}
