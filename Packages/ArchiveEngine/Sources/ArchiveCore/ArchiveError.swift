import Foundation

public enum ArchiveError: Error, Equatable, Sendable {
    case cannotOpen
    case notAnArchive
    case damaged
    case passwordRequired
    case wrongPassword
    case passwordTooLong
    case unsafePath(String)
    case unsupported
    case tooManyFiles
    case noSpace
    case cannotWrite
    /// A file that should be packed is gone, or it changed while it was read.
    case cannotRead(String)
    /// The archive was written, but a file in it is not protected with AES-256.
    case notProtected
}

extension ArchiveError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotOpen: "This archive cannot be opened."
        case .notAnArchive: "This file is not a ZIP or RAR archive, or its beginning is damaged."
        case .damaged: "This archive is damaged or a part of it is missing."
        case .passwordRequired: "This archive is protected. Enter the password."
        case .wrongPassword: "The password is wrong, or the archive is damaged."
        case .passwordTooLong: "This password is too long."
        case .unsafePath(let path): "\"\(path)\" is not a safe file name, so it was not extracted."
        case .unsupported: "This archive uses a method that OmniDocs does not support."
        case .tooManyFiles: "This archive holds too many files to open it here."
        case .noSpace: "There is not enough free space on this device."
        case .cannotWrite: "The files could not be saved."
        case .cannotRead(let name): "\"\(name)\" could not be read. It may have changed in the meantime."
        case .notProtected: "The archive could not be protected, so it was not saved."
        }
    }
}
