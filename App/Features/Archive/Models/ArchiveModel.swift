import ArchiveCore
import Foundation
import Observation
import StorageCore

/// The answer is the password, or any text for a yes.
enum ArchiveQuestion: Equatable, Sendable {
    case password(archive: String, isWrong: Bool)
    case warning(ArchiveWarning)
}

/// What all archives in one window share.
@MainActor
struct ArchiveContext {
    let library: any FileLibrary
    let tools: any ArchiveTools
    let jobs: JobCenter
    var limits = ArchiveLimits.standard
    let questions = Prompt<ArchiveQuestion, String>()
}

/// One open archive: what is inside, and what can be done with it. Only looking inside extracts nothing.
@MainActor
@Observable
final class ArchiveModel {
    enum State: Equatable {
        case loading
        case open
        case failed(String)
        /// Another part of the archive is not where this one lies.
        case incomplete(String)
    }

    let name: String
    /// Where the archive lies. Nil for one that was inside another archive.
    let file: FilePath?
    private(set) var state = State.loading
    private(set) var tree = ArchiveTree()
    /// Grows whenever the tree changes. Comparing two large trees would take too long.
    private(set) var version = 0
    /// Nil when the archive says clearly how its names are written.
    private(set) var nameEncoding: NameEncoding?

    private let context: ArchiveContext
    private let locate: @Sendable () async throws -> URL
    private var reader: (any ArchiveReading)?
    private var password: String?
    private var packedSize: Int64 = 0

    init(name: String, file: FilePath?, context: ArchiveContext, locate: @escaping @Sendable () async throws -> URL) {
        self.name = name
        self.file = file
        self.context = context
        self.locate = locate
    }

    // MARK: Looking inside

    /// For the screen, which also shows why it did not work.
    func load() async {
        if state == .open { return }
        state = .loading
        do {
            try await open()
        } catch is CancellationError {
            state = .failed("Opening was stopped.")
        } catch ArchiveError.missingPart(let name) {
            state = .incomplete(ArchiveError.missingPart(name).localizedDescription)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func open() async throws {
        let locate = locate, tools = context.tools
        reader = try await context.jobs.run("Opening \"\(name)\"") { _ in try await tools.reader(for: locate()) }
        try await show(encoding: nil)
        state = .open
    }

    /// For old archives whose names look wrong.
    func show(encoding: NameEncoding?) async throws {
        guard let reader else { throw ArchiveError.cannotOpen }
        let (contents, tree) = try await unlocking { password in
            // The names of an archive in many parts can take as long as its files.
            try await context.jobs.run("Opening \"\(name)\"") { _ in
                let contents = try await reader.contents(password: password, encoding: encoding)
                return (contents, try await Self.tree(of: contents.entries))
            }
        }
        self.tree = tree
        nameEncoding = contents.nameEncoding
        packedSize = contents.packedSize
        version += 1
    }

    /// Not on the main actor, because an archive can hold very many files.
    private nonisolated static func tree(of entries: [ArchiveEntry]) async throws -> ArchiveTree {
        try ArchiveTree(entries)
    }

    // MARK: Extracting

    /// Extracts the chosen items of one folder, or everything. Shows them only when all are complete.
    func extract(_ nodes: [ArchiveTree.Node]?, to folder: FilePath) async throws -> [FilePath] {
        let request = request(for: nodes), library = context.library
        try await confirm(request, in: folder)
        return try await run("Extracting \"\(name)\"", request) { reader, password, progress in
            try await library.create(in: folder) { work in
                try await request.unpack(with: reader, password: password, into: work, progress: progress)
            }
        }
    }

    /// Extracts to a place that nobody else sees, to look at a file or to share it.
    func copy(_ nodes: [ArchiveTree.Node]) async throws -> TemporaryCopy {
        let request = request(for: nodes)
        try await confirm(request, in: FilePath())
        return try await run("Opening \"\(nodes.first?.name ?? name)\"", request) { reader, password, progress in
            try await TemporaryCopy { work in
                try await request.unpack(with: reader, password: password, into: work, progress: progress)
            }
        }
    }

    private func request(for nodes: [ArchiveTree.Node]?) -> ExtractionRequest {
        guard let nodes else { return ExtractionRequest(entries: tree.allEntries, wrapper: wrapper) }
        return ExtractionRequest(
            entries: tree.entries(in: nodes.map(\.id)),
            base: nodes.first.map { tree.path(to: $0.id).dropLast() } ?? []
        )
    }

    /// Several items get a folder of their own, so that they do not mix with other files.
    private var wrapper: String? {
        let top = tree.children(of: nil)
        return top.count == 1 && !top[0].name.hasPrefix(".") ? nil : ArchiveFormat.title(of: name)
    }

    private func confirm(_ request: ExtractionRequest, in folder: FilePath) async throws {
        if let free = await context.library.freeSpace(in: folder), request.entries.totalSize > free {
            throw ArchiveError.noSpace
        }
        guard let warning = context.limits.warning(for: request.entries, packed: packedSize) else { return }
        _ = try await context.questions.ask(.warning(warning))
    }

    private func run<Value: Sendable>(
        _ title: String, _ request: ExtractionRequest,
        _ work: @escaping @Sendable (any ArchiveReading, String?, @escaping ProgressHandler) async throws -> Value
    ) async throws -> Value {
        guard let reader else { throw ArchiveError.cannotOpen }
        // Asks before the work starts, not in the middle of it.
        if password == nil, request.isProtected { try await askForPassword(isWrong: false) }
        return try await unlocking { password in
            try await context.jobs.run(title) { try await work(reader, password, $0) }
        }
    }

    // MARK: Password

    /// Repeats the work until the password is right or the user gives up.
    private func unlocking<Value: Sendable>(_ work: (String?) async throws -> Value) async throws -> Value {
        while true {
            do {
                return try await work(password)
            } catch ArchiveError.passwordRequired {
                try await askForPassword(isWrong: false)
            } catch ArchiveError.wrongPassword, ArchiveError.passwordTooLong {
                try await askForPassword(isWrong: true)
            }
        }
    }

    private func askForPassword(isWrong: Bool) async throws {
        password = nil
        password = try await context.questions.ask(.password(archive: name, isWrong: isWrong))
    }
}

/// A screen is the same as long as it shows the same archive.
extension ArchiveModel: Hashable {
    nonisolated static func == (left: ArchiveModel, right: ArchiveModel) -> Bool { left === right }
    nonisolated func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}

/// What to extract, and how much of the path the user has already gone into.
struct ExtractionRequest: Sendable {
    let entries: [ArchiveEntry]
    /// The folders around the chosen items. They are not created again at the target.
    var base: [String] = []
    /// A new folder around everything.
    var wrapper: String?

    var isProtected: Bool { entries.contains { $0.protection != .none } }

    /// Returns what belongs to the target.
    func unpack(
        with reader: any ArchiveReading, password: String?, into work: URL, progress: @escaping ProgressHandler
    ) async throws -> [URL] {
        if entries.isEmpty { return [] }
        if let wrapper {
            let folder = work.appendingPathComponent(wrapper, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try await reader.extract(entries, to: folder, password: password, progress: progress)
            return [folder]
        }
        try await reader.extract(entries, to: work, password: password, progress: progress)
        let folder = base.reduce(work) { $0.appendingPathComponent($1, isDirectory: true) }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
            .map { folder.appendingPathComponent($0) }
    }
}
