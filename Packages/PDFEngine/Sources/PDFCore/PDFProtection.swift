import Foundation

/// How a file is protected, and what the password that was used allows.
public struct PDFProtection: Hashable, Sendable {
    /// From the weakest to the strongest.
    public enum Cipher: Comparable, Hashable, Sendable {
        /// Unknown, or not the same for texts, pictures and attachments.
        case other
        /// Old and broken. Anyone with the right tool opens such a file.
        case rc4
        case aes128
        case aes256
    }

    public let cipher: Cipher
    public let permissions: PDFPermissions
    /// With the password for changes everything is allowed.
    public let isOwner: Bool

    public init(cipher: Cipher, permissions: PDFPermissions, isOwner: Bool) {
        self.cipher = cipher
        self.permissions = permissions
        self.isOwner = isOwner
    }

    public func allows(_ wanted: PDFPermissions) -> Bool {
        isOwner || permissions.isSuperset(of: wanted)
    }
}

/// What someone may do who has only the password for opening. The numbers are those of the PDF standard. Apps
/// have to respect them, but nothing enforces it: whoever can read a file can also copy it.
public struct PDFPermissions: OptionSet, Hashable, Sendable {
    public static let printing = PDFPermissions(rawValue: 4)
    public static let editing = PDFPermissions(rawValue: 8)
    public static let copying = PDFPermissions(rawValue: 16)
    public static let commenting = PDFPermissions(rawValue: 32)
    public static let fillingForms = PDFPermissions(rawValue: 256)
    /// Moving, turning and deleting pages.
    public static let arrangingPages = PDFPermissions(rawValue: 1024)
    public static let printingInHighQuality = PDFPermissions(rawValue: 2048)
    public static let all: PDFPermissions = [
        .printing, .editing, .copying, .commenting, .fillingForms, .arrangingPages, .printingInHighQuality,
    ]

    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// The passwords for a file that is going to be protected.
public struct PDFPasswords: Hashable, Sendable {
    /// Without it everyone can open the file, and only `permissions` limit what can be done with it.
    public let opening: String?
    /// Without it whoever opens the file may do everything.
    public let changing: String?
    public let permissions: PDFPermissions

    /// What the file gets as its second password. Without one, it is the first one in the form that Apple's apps
    /// need, so that these can open the file, too.
    public var second: String { changing ?? opening.map(PDFPassword.apart) ?? "" }

    /// Whether Apple's apps cannot open the file, because both passwords have a meaning of their own.
    public var isUnknownToApple: Bool {
        guard let opening, changing != nil else { return false }
        return !opening.utf8.elementsEqual(PDFPassword.apart(opening).utf8)
    }

    public init(opening: String?, changing: String? = nil, permissions: PDFPermissions = .all) throws(PDFError) {
        let opening = PDFPassword.prepared(opening), changing = PDFPassword.prepared(changing)
        guard opening != nil || changing != nil else { throw .passwordRequired }
        guard max(opening?.utf8.count ?? 0, changing?.utf8.count ?? 0) <= PDFPassword.maximumLength else {
            throw .passwordTooLong
        }
        if permissions != .all {
            guard let changing else { throw .ownerPasswordRequired }
            guard changing != opening else { throw .passwordsAreEqual }
        }
        self.opening = opening
        self.changing = changing
        self.permissions = permissions
    }
}

public enum PDFPassword {
    /// In UTF-8 bytes. The PDF standard ignores everything after them.
    public static let maximumLength = 127

    /// The same password can be typed in several binary forms. The standard says which one counts (SASLprep).
    /// An empty password is none.
    public static func prepared(_ password: String?) -> String? {
        let scalars = (password ?? "").unicodeScalars.filter { !invisible.contains($0) }
            .map { spaces.contains($0) ? " " : $0 }
        let prepared = String(String.UnicodeScalarView(scalars)).precomposedStringWithCompatibilityMapping
        return prepared.isEmpty ? nil : prepared
    }

    /// Some apps follow the standard, others take a password as it was typed, and those of Apple take letters
    /// apart. To open a file, try all of these.
    public static func forms(of password: String?) -> [String] {
        let typed = password ?? "", prepared = prepared(password) ?? ""
        // Swift takes two forms of the same letter for equal.
        return [typed, prepared, apart(typed)].reduce(into: []) { forms, form in
            if !forms.contains(where: { $0.utf8.elementsEqual(form.utf8) }) { forms.append(form) }
        }
    }

    /// "ü" as "u" with two dots. PDFKit knows no other form (seen with iOS 18.6).
    public static func apart(_ password: String) -> String { password.decomposedStringWithCanonicalMapping }

    private static let spaces = CharacterSet.whitespaces
    /// Hyphens at which a line may break, joiners and signs that only choose a variant (RFC 3454, table B.1).
    private static let invisible = CharacterSet(charactersIn: "\u{AD}\u{34F}\u{1806}\u{2060}\u{FEFF}")
        .union(CharacterSet(charactersIn: "\u{180B}"..."\u{180D}"))
        .union(CharacterSet(charactersIn: "\u{200B}"..."\u{200D}"))
        .union(CharacterSet(charactersIn: "\u{FE00}"..."\u{FE0F}"))
}
