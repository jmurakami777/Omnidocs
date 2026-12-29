import ArchiveCore
import Observation
import PDFCore
import StorageCore

/// What all windows share. Created once, as soon as the file storage is open.
@MainActor
@Observable
final class AppServices {
    let library: any FileLibrary
    let archives: any ArchiveTools
    let pdf: any PDFTools
    let jobs = JobCenter()
    let preferences = HubPreferences()
    let reading = PDFPreferences()
    let thumbnails: ThumbnailStore
    let keeper = JobKeeper()

    init(library: any FileLibrary, archives: any ArchiveTools, pdf: any PDFTools) {
        self.library = library
        self.archives = archives
        self.pdf = pdf
        thumbnails = ThumbnailStore(library: library)
    }
}
