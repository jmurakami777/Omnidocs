import CoreStorage
import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct LibrarySavingTests {
    private let folder: TemporaryFolder
    private let library: Library
    private let path = FilePath(.workspace, string: "Şertnama/보고서.pdf")

    init() async throws {
        folder = try TemporaryFolder()
        try folder.file("Documents/Şertnama/보고서.pdf", "old")
        library = try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support")
        )
    }

    private func save(_ content: String, over state: ItemState?, at path: FilePath? = nil) async throws -> ItemState {
        try await library.replace(path ?? self.path, expecting: state) { work in
            let new = work.appendingPathComponent("new version")
            try Data(content.utf8).write(to: new)
            return new
        }
    }

    private func content() throws -> String { try folder.content("Documents/Şertnama/보고서.pdf") }

    @Test func savesInPlace() async throws {
        let tag = try await library.createTag(named: "Möhüm", color: .red)
        try await library.setTag(tag, on: [path], isOn: true)
        try await library.setFavourite(true, for: [path])
        let opened = try await library.state(of: path)
        #expect(try await library.state(of: path) == opened)

        let first = try await save("new version", over: opened)
        #expect(first != opened)
        #expect(try await save("newer version", over: first) != first)
        #expect(try content() == "newer version")
        #expect(try folder.names("Documents/Şertnama") == ["보고서.pdf"])

        // The file system sees a new file. Neither the tags nor the star are lost.
        try await library.refresh()
        let item = try await library.item(at: path)
        #expect(item.tags == [tag])
        #expect(item.isFavourite)
        #expect(item.size == 13)
    }

    @Test func doesNotOverwriteTheChangesOfOthers() async throws {
        let opened = try await library.state(of: path)
        try folder.file("Documents/Şertnama/보고서.pdf", "from another device")
        await #expect(throws: StorageError.savedElsewhere("보고서.pdf")) { try await save("mine", over: opened) }
        #expect(try content() == "from another device")
        #expect(try folder.names("Documents/Şertnama") == ["보고서.pdf"])

        _ = try await save("mine", over: nil)
        #expect(try content() == "mine")
    }

    @Test func fetchesAFileFromAnotherPlace() async throws {
        let source = try folder.file("Elsewhere/Şertnama.pdf", "from another app"), work = try folder.folder("Work")
        let copy = try await library.fetch(source, into: work)
        #expect(copy.lastPathComponent == "Şertnama.pdf")
        #expect(try folder.content("Work/Şertnama.pdf") == "from another app")
        // A second one with the same name does not take its place.
        #expect(try await library.fetch(source, into: work) != copy)
        #expect(try folder.names("Work").count == 2)
        #expect(try folder.content("Elsewhere/Şertnama.pdf") == "from another app")

        let missing = folder.url.appendingPathComponent("Elsewhere/Нет.pdf")
        await #expect(throws: (any Error).self) { try await library.fetch(missing, into: work) }
        #expect(try folder.names("Work").count == 2)
    }

    @Test func aFailedSaveChangesNothing() async throws {
        let library = library, path = path
        await #expect(throws: StorageError.noSpace) {
            _ = try await library.replace(path, expecting: nil) { work in
                try Data("half".utf8).write(to: work.appendingPathComponent("half"))
                throw StorageError.noSpace
            }
        }
        let task = Task {
            _ = try await library.replace(path, expecting: nil) { work in
                let new = work.appendingPathComponent("complete")
                try Data("complete".utf8).write(to: new)
                withUnsafeCurrentTask { $0?.cancel() }
                return new
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(try content() == "old")
        #expect(try folder.names("Documents/Şertnama") == ["보고서.pdf"])

        let missing = FilePath(.workspace, string: "Şertnama/missing.pdf")
        await #expect(throws: StorageError.notFound("missing.pdf")) { try await save("x", over: nil, at: missing) }
        #expect(try folder.names("Documents/Şertnama") == ["보고서.pdf"])
    }

    @Test func savesAFileOutside() async throws {
        let file = try folder.file("Elsewhere/Договор.pdf", "old")
        let outside = try await library.addPlace(file)
        _ = try await save("new", over: library.state(of: outside), at: outside)
        #expect(try folder.content("Elsewhere/Договор.pdf") == "new")
        #expect(try folder.names("Elsewhere") == ["Договор.pdf"])
        #expect(try await library.item(at: outside).size == 3)
    }

    @Test func remembersWhatScreensAskFor() async throws {
        let memory = Data("page 7".utf8)
        #expect(try await library.memory(of: path) == nil)
        try await library.remember(memory, for: path)
        #expect(try await library.items(in: .recents).isEmpty)

        let moved = try await library.rename(path, to: "Hasabat.pdf")
        try await library.move([moved], to: FilePath())
        let new = FilePath(.workspace, string: "Hasabat.pdf")
        #expect(try await library.memory(of: new) == memory)
        #expect(try await library.memory(of: path) == nil)

        try await library.moveToTrash([new])
        #expect(try await library.memory(of: new) == nil)
        try await library.restore(library.trash())
        #expect(try await library.memory(of: new) == memory)

        try await library.remember(nil, for: new)
        #expect(try await library.memory(of: new) == nil)
        try await library.remember(memory, for: FilePath(.workspace, string: "missing.pdf"))
    }
}
