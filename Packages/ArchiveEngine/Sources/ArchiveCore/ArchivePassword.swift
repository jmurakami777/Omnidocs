import Foundation

public enum ArchivePassword {
    /// Limit of the AES extension in minizip-ng, in UTF-8 bytes.
    public static let maximumLength = 128

    /// Accented and Korean letters can be typed in two binary forms. Other archive tools use the composed one.
    /// An empty password is none.
    public static func composed(_ password: String?) -> String? {
        guard let password, !password.isEmpty else { return nil }
        return password.precomposedStringWithCanonicalMapping
    }

    /// For a ZIP file.
    public static func normalized(_ password: String?) throws(ArchiveError) -> String? {
        guard let password = composed(password) else { return nil }
        guard password.utf8.count <= maximumLength else { throw .passwordTooLong }
        return password
    }
}
