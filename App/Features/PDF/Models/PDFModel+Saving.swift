import Foundation
import PDFCore
import StorageCore

/// The way back to the file of the user.
extension PDFModel {
    /// Writes the shown version to the file. Does nothing if all of it is there already.
    /// - Parameter isForced: also when another app has saved something in the meantime.
    func save(isForced: Bool = false) async throws {
        // Two at once would take each other for another app.
        while let saving { try? await saving.value }
        guard hasUnsavedChanges else { return }
        if isOnlyForCopy { return try await saveCopy() }
        try await runAlone { try await self.write(expecting: isForced ? nil : self.state) }
    }

    private func runAlone(_ work: @escaping @MainActor () async throws -> Void) async throws {
        let task = Task {
            defer { saving = nil }
            try await work()
        }
        saving = task
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private func write(expecting state: ItemState?) async throws {
        guard let stage else { return }
        let draft = stage.draft, path = path, name = name, library = context.library, services = context.services
        let (state, losses) = try await context.jobs.run("Saving \"\(name)\"") { progress in
            let (copy, losses) = try await services.file(draft, named: name, progress: progress)
            return (
                try await library.replace(path, expecting: state) { try copy.file().copied(into: $0) }, losses
            )
        }
        noteSaved(Saved(stage: stage.id, changes: draft.version.changes), state: state)
        tell(losses)
        try? await remember()
    }

    /// Saves without asking anything, for example when the app goes to the background. What does not work now, for
    /// instance because the device is locked, is tried again later.
    func saveQuietly() async {
        // Where a copy goes and when, only the user says.
        if questions.question != nil || isOnlyForCopy { return }
        do {
            try await save()
        } catch StorageError.savedElsewhere {
            // Only the user can decide which one is right. The question comes when the file is closed.
        } catch is CancellationError {
            // The user has stopped it. The next change starts it again.
        } catch {
            problem = "Your last changes are not saved yet. \(error.localizedDescription)"
        }
    }

    /// Leaves the file as it was saved last, and goes on with a new one next to it.
    func saveCopy() async throws {
        while let saving { try? await saving.value }
        try await runAlone { try await self.writeCopy() }
    }

    private func writeCopy() async throws {
        guard let stage else { return }
        let draft = stage.draft, name = name, folder = folder
        let library = context.library, services = context.services
        let (path, state, losses) = try await context.jobs.run("Saving a copy of \"\(name)\"") { progress in
            let (copy, losses) = try await services.file(draft, named: name, progress: progress)
            let files = try await library.create(in: folder) { [try copy.file().copied(into: $0)] }
            guard let path = files.first else { throw StorageError.notFound(name) }
            return (path, try await library.state(of: path), losses)
        }
        noteSaved(Saved(stage: stage.id, changes: draft.version.changes), state: state, as: path)
        say("You are now working in \"\(path.name)\".")
        tell(losses)
        try? await remember()
        try? await library.markOpened(path)
    }

    // MARK: Closing

    /// False when the user wants to stay.
    func close() async -> Bool {
        if isBusy { return false }
        if hasOpenDraft || stage?.editor?.question != nil {
            say("Finish what you are doing here first. The file from the other app is in your documents.")
            return false
        }
        guard phase == .ready, let stage else { return true }
        let count = stage.editor?.coverCount ?? 0
        do {
            if count > 0, try await questions.ask(.covers(count)) != .giveUp { return false }
            return try await saveOrAsk()
        } catch {
            return false
        }
    }

    /// Goes on until the changes are safe or the user gives them up. Closing the question means staying.
    private func saveOrAsk() async throws -> Bool {
        var isForced = false, isCopy = false
        while true {
            do {
                try await isCopy ? saveCopy() : save(isForced: isForced)
                try? await remember()
                return true
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                isCopy = false
                let question = if case StorageError.savedElsewhere = error { PDFQuestion.savedElsewhere } else {
                    PDFQuestion.cannotSave(error.localizedDescription)
                }
                switch try await questions.ask(question) {
                case .goOn: isForced = true
                case .copy: isCopy = true
                case .giveUp: return true
                case .tryAgain, .password: break
                }
            }
        }
    }

    // MARK: Sharing

    /// The shown version as a file, for other apps and for printing.
    func share() async throws -> TemporaryCopy {
        guard let draft = stage?.draft else { throw PDFError.cannotOpen }
        let name = name, services = context.services
        let (copy, losses) = try await context.jobs.run("Preparing \"\(name)\"") { progress in
            try await services.file(draft, named: name, progress: progress)
        }
        tell(losses)
        return copy
    }
}
