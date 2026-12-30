import Observation
import StorageCore

/// What all windows share. Created once, as soon as the file storage is open.
@MainActor
@Observable
final class AppServices {
    let library: any FileLibrary
    let jobs = JobCenter()
    let preferences = HubPreferences()
    let thumbnails: ThumbnailStore
    let keeper = JobKeeper()

    init(library: any FileLibrary) {
        self.library = library
        thumbnails = ThumbnailStore(library: library)
    }
}
