import Foundation
import PDFCore

/// What the user enters before a PDF is protected.
struct PDFPasswordDraft: Equatable, Sendable {
    struct Right: Identifiable, Sendable {
        let title: String
        let permissions: PDFPermissions

        var id: String { title }
    }

    static let rights = [
        Right(title: "Print", permissions: [.printing, .printingInHighQuality]),
        Right(title: "Copy text and pictures", permissions: .copying),
        Right(title: "Mark and comment", permissions: .commenting),
        Right(title: "Fill in the form", permissions: .fillingForms),
        Right(title: "Move and delete pages", permissions: .arrangingPages),
        Right(title: "Change everything else", permissions: .editing),
    ]

    var opening = "", openingAgain = ""
    /// Whether people who open the file may do only some things with it.
    var isLimited = false
    var changing = "", changingAgain = ""
    var allowed: PDFPermissions = [.printing, .printingInHighQuality]

    func isAllowed(_ right: Right) -> Bool { allowed.isSuperset(of: right.permissions) }

    mutating func toggle(_ right: Right) {
        allowed = isAllowed(right) ? allowed.subtracting(right.permissions) : allowed.union(right.permissions)
    }

    func passwords() throws(PDFError) -> PDFPasswords {
        try PDFPasswords(
            opening: opening, changing: isLimited ? changing : nil, permissions: isLimited ? allowed : .all
        )
    }

    /// What has to be corrected first.
    var problem: String? {
        if opening.isEmpty, !isLimited { return "Enter a password." }
        if isLimited, changing.isEmpty { return "Enter a password for changes." }
        if opening != openingAgain || (isLimited && changing != changingAgain) {
            return "The two passwords are different."
        }
        do {
            _ = try passwords()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// What the user should know, although it works.
    var warning: String? {
        guard problem == nil, (try? passwords())?.isUnknownToApple == true else { return nil }
        return """
            With two passwords and letters such as ü or 가 in the first one, Apple's own apps cannot open the file. \
            OmniDocs and Adobe Acrobat can.
            """
    }
}
