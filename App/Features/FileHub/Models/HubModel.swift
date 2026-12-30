import ArchiveCore
import Foundation
import Observation
import PDFCore
import StorageCore

/// One window of the file hub: where the user is, and everything that can be done with files there.
@MainActor
@Observable
final class HubModel {
    struct Problem: Equatable {
        var title = "This did not work"
        let message: String
    }

    /// Good news, with the way to the new files.
    struct Notice: Equatable {
        let message: String
        let folder: FilePath
    }

    var section: HubLocation? {
        didSet {
            guard section != oldValue else { return }
            opening?.task.cancel()
            path = []
        }
    }
    var path: [HubLocation] = [] {
        didSet { if path != oldValue { opening?.task.cancel() } }
    }
    var problem: Problem?
    var notice: Notice?
    /// The file that Quick Look shows.
    var preview: URL? {
        didSet { if preview == nil { previewCopy = nil } }
    }
    /// The document that covers the window.
    var document: OpenDocument?
    /// A file from an archive. It is deleted as soon as nobody looks at it any more.
    @ObservationIgnored private var previewCopy: TemporaryCopy?
    /// What the user has tapped and is still waiting for.
    @ObservationIgnored private var opening: (target: AnyHashable, task: Task<Bool, Never>)?

    private(set) var tags: [Tag] = []
    private(set) var places: [OutsidePlace] = []

    let library: any FileLibrary
    let jobs: JobCenter
    let archives: ArchiveContext
    let pdf: PDFContext
    let word: WordPreferences
    /// Excel files need it to make rows as high as their texts.
    let sheetMeasure: SheetMeasure
    let slides: SlideTools
    /// An open document has questions of its own.
    let pdfQuestions = Prompt<PDFQuestion, PDFAnswer>()

    init(
        library: any FileLibrary, tools: any ArchiveTools, pdf: PDFContext, word: WordPreferences, jobs: JobCenter,
        sheetMeasure: SheetMeasure, slides: SlideTools, start: FilePath = FilePath()
    ) {
        self.library = library
        self.jobs = jobs
        self.pdf = pdf
        self.word = word
        self.sheetMeasure = sheetMeasure
        self.slides = slides
        archives = ArchiveContext(library: library, tools: tools, jobs: jobs)
        show(start)
    }

    /// What the user sees right now.
    var location: HubLocation? { path.last ?? section }

    /// Opens every folder on the way, so that "back" goes up one level at a time.
    func show(_ folder: FilePath) {
        section = .folder(FilePath(folder.place))
        path = sequence(first: folder, next: \.parent).prefix { !$0.isRoot }.reversed().map(HubLocation.folder)
    }

    func title(of location: HubLocation) -> String {
        switch location {
        case .folder(let folder) where !folder.isRoot: folder.name
        case .folder(let folder): places.first { $0.path == folder }?.name ?? "Files"
        case .collection(.recents): "Recents"
        case .collection(.favourites): "Favourites"
        case .collection(.tag(let id)): tags.first { $0.id == id }?.name ?? "Tag"
        case .trash: "Recently deleted"
        case .microsoftForms: "Microsoft Forms"
        case .archive(let archive, let folder): folder.flatMap { archive.tree.node($0)?.name } ?? archive.name
        }
    }

    /// For lists with files from several folders. Nil for the top level of the app's own storage.
    func placeName(of file: FilePath) -> String? {
        let place = places.first { $0.path == FilePath(file.place) }?.name
        let names = [place].compactMap { $0 } + file.components.dropLast()
        return names.isEmpty ? nil : names.joined(separator: "/")
    }

    // MARK: Sidebar

    /// Folders the user added. Single files that other apps opened are only shown under "Recents".
    var folders: [OutsidePlace] { places.filter(\.isFolder) }

    func follow() async {
        let updates = await library.updates(in: nil)
        await load()
        for await _ in updates { await load() }
    }

    private func load() async {
        await attempt {
            tags = try await library.tags()
            places = try await library.places()
        }
        if case .collection(.tag(let id)) = section, !tags.contains(where: { $0.id == id }) { section = .files }
        if case .folder(let folder) = section, case .outside(let id) = folder.place,
           !places.contains(where: { $0.id == id }) {
            section = .files
        }
    }

    /// The files may have changed while the app was in the background.
    func refresh() async {
        await attempt { try await library.refresh() }
    }

    // MARK: Opening

    func open(_ item: FileItem) async {
        if item.isFolder {
            push(.folder(item.path))
        } else {
            await openFile(item.path, isDownloaded: item.isDownloaded)
        }
    }

    /// A file that another app opened with OmniDocs.
    func receive(_ file: URL) async {
        await attempt {
            let received = try await library.receive(file)
            if document?.path != received, await clearScreen() { await openFile(received, isDownloaded: true) }
        }
    }

    /// Closes what covers the window. False when the user wants to stay in the open document.
    private func clearScreen() async -> Bool {
        if document == nil, preview == nil { return true }
        if let document, !(await document.close()) { return false }
        document = nil
        preview = nil
        // While something leaves the screen, iOS shows nothing new.
        try? await Task.sleep(for: .milliseconds(600))
        return true
    }

    func openFile(_ file: FilePath, isDownloaded: Bool) async {
        let library = library, jobs = jobs
        if ArchiveFormat.canOpen(fileExtension: FileName.split(file.name).fileExtension) {
            if case .archive(let open, nil) = path.last, open.file == file { return }
            path.append(.archive(archive(file), folder: nil))
        } else if let new = document(for: file) {
            opening?.task.cancel()
            if document?.path != file { document = new }
        } else {
            let isShown = await open(file) {
                try await isDownloaded
                    ? library.url(for: file)
                    : jobs.run("Downloading \"\(file.name)\"") { _ in try await library.url(for: file) }
            } show: { url in
                self.preview = url
            }
            if !isShown { return }
        }
        await attempt { try await library.markOpened(file) }
    }

    /// A quick second tap must not open the same screen twice.
    func push(_ location: HubLocation) {
        if path.last != location { path.append(location) }
    }

    /// Opens something that can take a while. A second tap on the same thing changes nothing. Once the user has
    /// tapped something else or gone to another screen, it no longer appears.
    @discardableResult
    func open<Value: Sendable>(
        _ target: AnyHashable, _ prepare: @escaping @MainActor () async throws -> Value,
        show: @escaping @MainActor (Value) -> Void
    ) async -> Bool {
        if let opening, !opening.task.isCancelled {
            if opening.target == target { return false }
            opening.task.cancel()
        }
        let task = Task {
            await attempt {
                let value = try await prepare()
                try Task.checkCancellation()
                show(value)
                return true
            } ?? false
        }
        opening = (target, task)
        let isShown = await task.value
        if opening?.task == task { opening = nil }
        return isShown
    }

    /// Quick Look shows a file that exists only for this.
    func show(_ copy: TemporaryCopy, _ file: URL) {
        previewCopy = copy
        preview = file
    }

    func urls(for items: [FileItem]) async -> [URL] {
        await attempt {
            let library = library
            return try await jobs.run("Preparing") { _ in
                var urls: [URL] = []
                for item in items { urls.append(try await library.url(for: item.path)) }
                return urls
            }
        } ?? []
    }

    // MARK: Changing files

    /// iOS gives access to a single file from outside, but not to its folder. So it can be moved into
    /// the app, but not renamed or duplicated where it is.
    func isInOpenFolder(_ file: FilePath) -> Bool {
        !places.contains { !$0.isFolder && $0.path == file }
    }

    func createFolder(named name: String, in folder: FilePath) async {
        await attempt { _ = try await library.createFolder(named: name, in: folder) }
    }

    func rename(_ item: FileItem, to typed: String) async {
        let name = FileName.renamed(item.name, to: typed, isFolder: item.isFolder)
        await attempt { _ = try await library.rename(item.path, to: name) }
    }

    func moveToTrash(_ items: [FileItem]) async {
        let library = library, paths = items.map(\.path)
        await run("Deleting \(Self.summary(items))") { try await library.moveToTrash(paths) }
    }

    func duplicate(_ items: [FileItem]) async {
        let library = library, paths = items.map(\.path)
        await run("Duplicating \(Self.summary(items))") { try await library.duplicate(paths) }
    }

    func move(_ paths: [FilePath], to folder: FilePath) async {
        let library = library
        await run("Moving \(Self.summary(paths))") { try await library.move(paths, to: folder) }
    }

    func copy(_ paths: [FilePath], to folder: FilePath) async {
        let library = library
        await run("Copying \(Self.summary(paths))") { try await library.copy(paths, to: folder) }
    }

    func add(_ files: [URL], to folder: FilePath) async {
        let library = library
        await run("Adding \(files.count == 1 ? "a file" : "\(files.count) files")") {
            _ = try await library.add(files, to: folder)
        }
    }

    // MARK: Tags and favourites

    func setFavourite(_ isFavourite: Bool, for items: [FileItem]) async {
        await attempt { try await library.setFavourite(isFavourite, for: items.map(\.path)) }
    }

    func setTag(_ tag: Tag, on items: [FileItem], isOn: Bool) async {
        await attempt { try await library.setTag(tag, on: items.map(\.path), isOn: isOn) }
    }

    func createTag(named name: String, color: TagColor) async -> Tag? {
        await attempt { try await library.createTag(named: name, color: color) }
    }

    func update(_ tag: Tag) async {
        await attempt { try await library.update(tag) }
    }

    func delete(_ tag: Tag) async {
        await attempt { try await library.delete(tag) }
    }

    // MARK: Places

    func addPlace(_ folder: URL) async {
        await attempt { show(try await library.addPlace(folder)) }
    }

    func removePlace(_ place: OutsidePlace) async {
        await attempt { try await library.removePlace(place.id) }
    }

    // MARK: Problems

    /// Shows what went wrong. A job that the user stopped is not a problem.
    func report(_ error: any Error) {
        if error is CancellationError { return }
        problem = Problem(message: error.localizedDescription)
    }

    @discardableResult
    func attempt<Value>(_ work: () async throws -> Value) async -> Value? {
        do {
            return try await work()
        } catch {
            report(error)
            return nil
        }
    }

    private func run(_ title: String, _ work: @escaping @Sendable () async throws -> Void) async {
        await attempt { try await jobs.run(title) { _ in try await work() } }
    }

    private static func summary(_ items: [FileItem]) -> String { summary(items.map(\.path)) }

    private static func summary(_ paths: [FilePath]) -> String {
        paths.count == 1 ? "\"\(paths[0].name)\"" : "\(paths.count) items"
    }
}
