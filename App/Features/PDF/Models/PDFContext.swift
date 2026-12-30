import Foundation
import PDFCore
import StorageCore

/// Everything that reads and writes PDF files, behind protocols.
struct PDFServices: Sendable {
    let tools: any PDFTools
    let changer: any PDFChanging
    let protector: any PDFProtecting
    let measure: PDFEditor.TextMeasure
}

/// What has to be settled in the middle of some work.
enum PDFQuestion: Equatable, Sendable {
    /// - Parameter isForChanges: the one that opened the file is not enough.
    case password(file: String, isForChanges: Bool, isWrong: Bool)
    /// A change makes every digital signature worthless.
    case signed
    case savedElsewhere
    case cannotSave(String)
    /// So many areas are marked, but not blacked out.
    case covers(Int)
    case flatten(PDFVersion.Flattening)
    case revert
}

enum PDFAnswer: Equatable, Sendable {
    case password(String)
    case goOn
    /// Leave the file as it is and work with a new one.
    case copy
    case tryAgain
    /// Without what was not saved.
    case giveUp
}

/// What all PDF files in one window share.
@MainActor
struct PDFContext {
    let library: any FileLibrary
    let services: PDFServices
    let jobs: JobCenter
    let preferences: PDFPreferences
    let signatures: PDFSignatures
}

/// What the user wants to do. The author of a protected file may have allowed only some of it.
enum PDFPurpose: Sendable {
    case marking, filling, arranging, editing, copying
    /// Other passwords. Only the author decides about them.
    case protecting

    /// One of these is enough.
    var permissions: [PDFPermissions] {
        switch self {
        case .marking: [.commenting]
        case .filling: [.fillingForms, .commenting]
        case .arranging: [.arrangingPages, .editing]
        case .editing: [.editing]
        case .copying: [.copying]
        case .protecting: []
        }
    }
}

extension PDFProtection {
    func allows(_ purpose: PDFPurpose) -> Bool { isOwner || purpose.permissions.contains { allows($0) } }
}
