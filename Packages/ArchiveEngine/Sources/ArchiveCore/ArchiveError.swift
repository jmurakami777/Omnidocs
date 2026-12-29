import Foundation

public enum ArchiveError: Error, Equatable, Sendable {
    case cannotOpen
    case damaged
    case passwordRequired
    case wrongPassword
    case passwordTooLong
    case unsafePath(String)
    case unsupported
    case tooLarge
    case cannotWrite
}

extension ArchiveError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .cannotOpen: "This archive cannot be opened."
        case .damaged: "This archive is damaged or a part of it is missing."
        case .passwordRequired: "This archive is protected. Enter the password."
        case .wrongPassword: "The password is wrong, or the archive is damaged."
        case .passwordTooLong: "This password is too long."
        case .unsafePath(let path): "\"\(path)\" is not a safe file name, so it was not extracted."
        case .unsupported: "This archive uses a method that OmniDocs does not support."
        case .tooLarge: "This file is too large to open here. Extract it instead."
        case .cannotWrite: "The archive could not be saved."
        }
    }
}
