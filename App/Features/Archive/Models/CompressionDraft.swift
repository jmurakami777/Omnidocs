import ArchiveCore
import Foundation
import StorageCore

/// What the user enters before files are packed into a ZIP file.
struct CompressionDraft: Equatable, Sendable {
    var name: String
    var level = CompressionLevel.normal
    var isProtected = false
    var password = ""
    var repetition = ""

    init(for items: [FileItem]) {
        guard items.count == 1, let item = items.first else {
            name = "Archive"
            return
        }
        name = item.isFolder ? item.name : FileName.split(item.name).stem
    }

    /// What has to be corrected first.
    var problem: String? {
        do {
            _ = try FileName.validated(fileName)
            guard isProtected else { return nil }
            guard try ArchivePassword.normalized(password) != nil else { return "Enter a password." }
        } catch {
            return error.localizedDescription
        }
        return password == repetition ? nil : "The two passwords are different."
    }

    var fileName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty || typed.lowercased().hasSuffix(".zip") ? typed : typed + ".zip"
    }

    var usedPassword: String? { isProtected ? password : nil }
}
