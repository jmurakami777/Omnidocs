import Foundation
import Observation
import StorageCore

/// Has the content of an open document.
@MainActor
protocol DocumentSource: AnyObject {
    /// Fetches the last changes, if they can still be on their way.
    func catchUp() async
    /// Writes everything that is known at this moment. Nil when the document has not been opened.
    func writer() -> DocumentFile.Writer?
}

/// The file of an open document: the way back to it, and what stands in the way. The same for all documents that
/// are written as a whole.
@MainActor
@Observable
final class DocumentFile {
    /// Gets a place where there is nothing yet.
    typealias Writer = @Sendable (URL) async throws -> Void

    enum Question: Equatable, Sendable {
        case savedElsewhere
        case cannotSave(String)
    }

    enum Answer: Equatable, Sendable {
        case goOn
        /// Leave the file as it is and work with a new one.
        case copy
        case tryAgain
        /// Without what was not saved.
        case giveUp
    }

    /// Another one after "Save as a copy".
    private(set) var path: FilePath
    /// Where new files go.
    let folder: FilePath
    let library: any FileLibrary
    let jobs: JobCenter
    let questions: Prompt<Question, Answer>
    @ObservationIgnored weak var source: (any DocumentSource)?

    /// Why something did not work.
    var problem: String?
    /// Something that the user should know, although it worked.
    var notice: String?

    /// Goes up with every change.
    private(set) var version = 0
    private var savedVersion = 0
    /// What the file was like when it was opened or saved last. Another app can change it at any time.
    @ObservationIgnored private var state: ItemState?
    @ObservationIgnored private var saving: Task<Void, any Error>?

    init(
        path: FilePath, folder: FilePath, library: any FileLibrary, jobs: JobCenter,
        questions: Prompt<Question, Answer> = Prompt()
    ) {
        self.path = path
        self.folder = folder
        self.library = library
        self.jobs = jobs
        self.questions = questions
    }

    var name: String { path.name }
    var hasUnsavedChanges: Bool { version != savedVersion }
    var isSaving: Bool { saving != nil }

    func noteChange() { version += 1 }

    /// The document works with this copy, whatever happens to the file.
    func makeCopy() async throws -> TemporaryCopy {
        let url = try await library.url(for: path)
        // Before the copy, so that no change goes unnoticed.
        state = try await library.state(of: path)
        return try await TemporaryCopy { [try url.copied(into: $0)] }
    }

    /// Shows why something did not work. What the user has stopped is not a problem.
    @discardableResult
    func attempt<Value>(_ work: () async throws -> Value) async -> Value? {
        do {
            return try await work()
        } catch {
            if !(error is CancellationError) { problem = error.localizedDescription }
            return nil
        }
    }

    /// Good news and warnings can come at the same moment.
    func say(_ text: String) { notice = [notice, text].compactMap(\.self).joined(separator: "\n\n") }

    // MARK: Saving

    /// Does nothing if everything is in the file already.
    /// - Parameters:
    ///   - isForced: also when another app has saved something in the meantime.
    ///   - catchesUp: false when there is no time to wait for the last change.
    func save(isForced: Bool = false, catchesUp: Bool = true) async throws {
        try await runAlone(catchesUp: catchesUp) { try await self.write(expecting: isForced ? nil : self.state) }
    }

    private func runAlone(
        catchesUp: Bool = true, _ work: @escaping @MainActor () async throws -> Void
    ) async throws {
        // Two at once would take each other for another app.
        while let saving { try? await saving.value }
        let task = Task {
            defer { saving = nil }
            if catchesUp { await source?.catchUp() }
            try await work()
        }
        saving = task
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func write(expecting state: ItemState?) async throws {
        guard hasUnsavedChanges, let write = source?.writer() else { return }
        let version = version, path = path, library = library
        self.state = try await jobs.run("Saving \"\(name)\"") { _ in
            try await library.replace(path, expecting: state) { folder in
                let file = folder.appendingPathComponent(path.name)
                try await write(file)
                return file
            }
        }
        savedVersion = version
    }

    /// Saves without asking anything, for example when the app goes to the background. What does not work now, for
    /// instance because the device is locked, is tried again later.
    func saveQuietly(catchesUp: Bool = true) async {
        if questions.question != nil { return }
        do {
            try await save(catchesUp: catchesUp)
        } catch StorageError.savedElsewhere {
            // Only the user can decide which one is right. The question comes when the document is closed.
        } catch is CancellationError {
            // The user has stopped it. The next change starts it again.
        } catch {
            problem = "Your last changes are not saved yet. \(error.localizedDescription)"
        }
    }

    /// Leaves the file as it was saved last, and goes on with a new one next to it.
    func saveCopy() async throws { try await runAlone { try await self.writeCopy() } }

    private func writeCopy() async throws {
        guard let write = source?.writer() else { throw CancellationError() }
        let version = version, name = name, folder = folder, library = library
        let (path, state) = try await jobs.run("Saving a copy of \"\(name)\"") { _ in
            let files = try await library.create(in: folder) { folder in
                let file = folder.appendingPathComponent(name)
                try await write(file)
                return [file]
            }
            guard let path = files.first else { throw StorageError.notFound(name) }
            return (path, try await library.state(of: path))
        }
        (self.path, self.state, savedVersion) = (path, state, version)
        say("You are now working in \"\(path.name)\".")
        try? await library.markOpened(path)
    }

    /// The document as it is on the screen, for other apps.
    func share() async throws -> TemporaryCopy {
        await source?.catchUp()
        guard let write = source?.writer() else { throw CancellationError() }
        let name = name
        return try await jobs.run("Preparing \"\(name)\"") { _ in
            try await TemporaryCopy { folder in
                let file = folder.appendingPathComponent(name)
                try await write(file)
                return [file]
            }
        }
    }

    // MARK: Closing

    /// False when the user wants to stay.
    func close() async -> Bool {
        do {
            try await saveOrAsk()
            return true
        } catch {
            return false
        }
    }

    /// Goes on until the changes are safe or the user gives them up. Closing the question means staying.
    private func saveOrAsk() async throws {
        var isForced = false, isCopy = false
        while true {
            do {
                try await isCopy ? saveCopy() : save(isForced: isForced)
                (isForced, isCopy) = (false, false)
                // Somebody may have gone on writing in the meantime.
                await source?.catchUp()
                if !hasUnsavedChanges || source?.writer() == nil { return }
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                isCopy = false
                let question = if case StorageError.savedElsewhere = error { Question.savedElsewhere } else {
                    Question.cannotSave(error.localizedDescription)
                }
                switch try await questions.ask(question) {
                case .goOn: isForced = true
                case .copy: isCopy = true
                case .giveUp: return
                case .tryAgain: break
                }
            }
        }
    }
}
