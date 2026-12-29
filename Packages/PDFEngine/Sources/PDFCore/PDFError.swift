import Foundation

public enum PDFError: Error, Equatable, Sendable {
    case cannotOpen
    case damaged
    case passwordRequired
    case wrongPassword
    case passwordTooLong
    /// What the user wants needs the password for changes. The one for opening is not enough.
    case ownerPasswordRequired
    /// Whoever can open the file could also lift the limits.
    case passwordsAreEqual
    case unsupported
    case tooMuchMemory
    case noSpace
    case cannotWrite
    /// The file was written, but it is not protected as it should be.
    case notProtected
}

extension PDFError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotOpen: "This PDF cannot be opened."
        case .damaged: "This file is not a PDF, or it is damaged."
        case .passwordRequired: "This PDF is protected. Enter the password."
        case .wrongPassword: "The password was wrong."
        case .passwordTooLong: "This password is too long."
        case .ownerPasswordRequired: "The author has limited what can be done with this PDF. "
            + "Enter the password for changes."
        case .passwordsAreEqual: "The password for changes must be another one than the password for opening."
        case .unsupported: "This PDF is protected in a way that OmniDocs does not support."
        case .tooMuchMemory: "This PDF needs more memory than this device can spare."
        case .noSpace: "There is not enough free space on this device."
        case .cannotWrite: "The PDF could not be saved."
        case .notProtected: "The PDF could not be protected, so it was not saved."
        }
    }
}
