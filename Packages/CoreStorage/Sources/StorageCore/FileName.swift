import Foundation

public enum FileName {
    /// Limit of the file system, in UTF-8 bytes. A Korean letter takes three.
    public static let maximumLength = 255

    private static let forbidden: Set<Unicode.Scalar> = ["/", ":", "\0"]

    /// Checks a name typed by the user.
    public static func validated(_ typed: String) throws(StorageError) -> String {
        let name = typed.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCanonicalMapping
        guard !name.isEmpty, name.unicodeScalars.first != ".",
              !name.unicodeScalars.contains(where: forbidden.contains)
        else { throw .invalidName }
        guard name.utf8.count <= maximumLength else { throw .nameTooLong }
        return name
    }

    /// "report.docx" becomes ("report", "docx"). A leading dot does not start an extension.
    public static func split(_ name: String) -> (stem: String, fileExtension: String) {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex, name.index(after: dot) != name.endIndex else {
            return (name, "")
        }
        return (String(name[..<dot]), String(name[name.index(after: dot)...]))
    }

    /// The new name when the user renames `name` without seeing its extension. "report.docx" and the
    /// typed text "annex" give "annex.docx".
    public static func renamed(_ name: String, to typed: String, isFolder: Bool = false) -> String {
        let fileExtension = isFolder ? "" : split(name).fileExtension
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty, !fileExtension.isEmpty,
              split(typed).fileExtension.lowercased() != fileExtension.lowercased()
        else { return typed }
        return "\(typed).\(fileExtension)"
    }

    /// "report.docx" with number 2 becomes "report 2.docx". Folder names have no extension.
    ///
    /// A number that is already there stays: a copy of "Annex 2.pdf" must not pass for "Annex 3.pdf".
    public static func numbered(_ name: String, _ number: Int, isFolder: Bool = false) -> String {
        guard number > 1 else { return name }
        let parts = isFolder ? (stem: name, fileExtension: "") : split(name)
        let ending = " \(number)" + (parts.fileExtension.isEmpty ? "" : ".\(parts.fileExtension)")

        var stem = parts.stem
        while !stem.isEmpty, stem.utf8.count + ending.utf8.count > maximumLength {
            stem.removeLast()
        }
        return stem + ending
    }
}
