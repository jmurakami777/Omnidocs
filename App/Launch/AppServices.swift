import ArchiveCore
import Foundation
import Observation
import StorageCore

/// What all windows share. Created once, as soon as the file storage is open.
@MainActor
@Observable
final class AppServices {
    let library: any FileLibrary
    let archives: any ArchiveTools
    /// Shared by all PDF files, whichever window shows them.
    let pdf: PDFContext
    let word = WordPreferences()
    let jobs = JobCenter()
    let preferences = HubPreferences()
    let thumbnails: ThumbnailStore
    let keeper = JobKeeper()

    /// - Parameter signatures: the file in which the signatures of the user are kept.
    init(library: any FileLibrary, archives: any ArchiveTools, pdf: PDFServices, signatures: URL) {
        self.library = library
        self.archives = archives
        self.pdf = PDFContext(
            library: library, services: pdf, jobs: jobs, preferences: PDFPreferences(),
            signatures: PDFSignatures(file: signatures)
        )
        thumbnails = ThumbnailStore(library: library)
    }
}
