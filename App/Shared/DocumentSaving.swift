import SwiftUI

extension View {
    /// Writes the changes into the file when the user makes a pause or leaves the app.
    func savesByItself(_ file: DocumentFile) -> some View {
        savesByItself(version: file.version, hasChanges: file.hasUnsavedChanges) {
            await file.source?.catchUp()
        } save: { isInBackground in
            // Nobody answers there any more.
            await file.saveQuietly(catchesUp: !isInBackground)
        }
    }

    /// - Parameters:
    ///   - version: something else after every change.
    ///   - catchUp: fetches the last changes, a moment before the app may go to the background.
    func savesByItself(
        version: some Equatable, hasChanges: Bool, catchUp: @escaping @MainActor () async -> Void = {},
        save: @escaping @MainActor (_ isInBackground: Bool) async -> Void
    ) -> some View {
        modifier(DocumentSaving(version: version, hasChanges: hasChanges, catchUp: catchUp, save: save))
    }
}

private struct DocumentSaving<Version: Equatable>: ViewModifier {
    @Environment(\.scenePhase) private var phase
    let version: Version
    let hasChanges: Bool
    let catchUp: @MainActor () async -> Void
    let save: @MainActor (_ isInBackground: Bool) async -> Void

    func body(content: Content) -> some View {
        content
            // Every change starts the time anew.
            .task(id: version) {
                guard hasChanges, (try? await Task.sleep(for: .seconds(20))) != nil else { return }
                // The next change shall not stop the work.
                Task { await save(false) }
            }
            .onChange(of: phase) { _, phase in
                switch phase {
                case .inactive: Task { await catchUp() }
                case .background: JobKeeper.finish("Saving") { await save(true) }
                // What did not work while the device was locked works now.
                case .active: Task { await save(false) }
                @unknown default: break
                }
            }
    }
}
