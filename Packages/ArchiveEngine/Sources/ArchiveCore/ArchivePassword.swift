import Foundation

public enum ArchivePassword {
    /// Limit of the AES extension in minizip-ng, in UTF-8 bytes.
    public static let maximumLength = 128

    /// Accented and Korean letters can be typed in two binary forms. Other ZIP tools use the composed one.
    /// An empty password is none.
    public static func normalized(_ password: String?) throws(ArchiveError) -> String? {
        guard let password, !password.isEmpty else { return nil }
        let composed = password.precomposedStringWithCanonicalMapping
        guard composed.utf8.count <= maximumLength else { throw .passwordTooLong }
        return composed
    }
}
