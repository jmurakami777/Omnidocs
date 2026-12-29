import Foundation
import StorageCore
import StorageTestSupport
import Testing

struct FileOperationsTests {
    static let names = ["Türkmençe çözgüt.txt", "Справка ёж.txt", "보고서.txt"]

    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    @Test func createsAFolderOnlyOnce() throws {
        let created = try FileOperations.createFolder(named: " Şertnamalar ", in: folder.url)
        #expect(created.lastPathComponent == "Şertnamalar")
        #expect(FileOperations.isFolder(created))
        #expect(throws: StorageError.nameTaken("Şertnamalar")) {
            try FileOperations.createFolder(named: "Şertnamalar", in: folder.url)
        }
        #expect(throws: StorageError.invalidName) { try FileOperations.createFolder(named: "../x", in: folder.url) }
    }

    @Test(arguments: names)
    func neverOverwritesAFile(name: String) throws {
        let source = try folder.file("source/\(name)", "new")
        try folder.file("target/\(name)", "old")
        let target = folder.url.appendingPathComponent("target")

        let copy = try FileOperations.copy(source, into: target)
        let moved = try FileOperations.move(source, into: target)

        #expect(copy.lastPathComponent == FileName.numbered(name, 2))
        #expect(moved.lastPathComponent == FileName.numbered(name, 3))
        #expect(try folder.content("target/\(name)") == "old")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "new")
        #expect(try String(contentsOf: moved, encoding: .utf8) == "new")
        #expect(try folder.names("source").isEmpty)
    }

    @Test func numbersFoldersAtTheEnd() throws {
        try folder.file("v1.0/a.txt", "1")
        let copy = try FileOperations.copy(folder.url.appendingPathComponent("v1.0"), into: folder.url)
        #expect(copy.lastPathComponent == "v1.0 2")
        #expect(try folder.content("v1.0 2/a.txt") == "1")
    }

    @Test func aFailedCopyLeavesNothingBehind() throws {
        try folder.file("source/a.txt", "1")
        let locked = try folder.file("source/b.txt", "2")
        let target = try folder.folder("target")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)

        #expect(throws: StorageError.self) {
            try FileOperations.copy(folder.url.appendingPathComponent("source"), into: target)
        }
        #expect(try folder.names("target").isEmpty)
    }

    /// For a drive or a cloud service that offers no folder for unfinished work.
    @Test func unfinishedWorkIsHidden() throws {
        let source = try folder.file("source/보고서.txt", "1")
        let target = try folder.folder("target")
        let work = try WorkFolder(hiddenIn: target)
        let copy = try work.copy(source)
        #expect(try FolderListing.entries(in: target).isEmpty)

        #expect(try FileOperations.move(copy, into: target).lastPathComponent == "보고서.txt")
        work.remove()
        #expect(try folder.names("target") == ["보고서.txt"])
        #expect(try folder.content("target/보고서.txt") == "1")

        let missing = folder.url.appendingPathComponent("missing")
        #expect(throws: StorageError.notFound("missing")) { try WorkFolder(hiddenIn: missing) }
    }

    /// iOS can end the app in the middle of the work.
    @Test func removesUnfinishedWorkOfEarlierDays() throws {
        let target = try folder.folder("target")
        let old = try WorkFolder(hiddenIn: target).url, young = try WorkFolder(hiddenIn: target).url
        let foreign = try folder.folder("target/.foreign")
        for url in [old, foreign] {
            let date = Date.now.addingTimeInterval(-48 * 3_600)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }
        let new = try WorkFolder(hiddenIn: target).url
        #expect(try Set(folder.names("target")) == Set([foreign, young, new].map(\.lastPathComponent)))
    }

    @Test(arguments: names)
    func renames(name: String) throws {
        let file = try folder.file("a.txt", "1")
        #expect(try FileOperations.rename(file, to: name).lastPathComponent == name)
        #expect(try folder.names() == [name])
        #expect(try folder.content(name) == "1")
    }

    @Test func aTakenNameChangesNothing() throws {
        let file = try folder.file("a.txt", "1")
        try folder.file("b.txt", "2")
        #expect(throws: StorageError.nameTaken("b.txt")) { try FileOperations.rename(file, to: "b.txt") }
        #expect(try folder.content("a.txt") == "1")
        #expect(try folder.content("b.txt") == "2")
    }

    @Test func changesOnlyTheCase() throws {
        let file = try folder.file("report.txt", "1")
        #expect(try FileOperations.rename(file, to: "Report.txt").lastPathComponent == "Report.txt")
        #expect(try folder.names() == ["Report.txt"])
        let same = folder.url.appendingPathComponent("Report.txt")
        #expect(try FileOperations.rename(same, to: "Report.txt") == same)
    }

    @Test func twoNamesThatDifferOnlyInCaseStayTwoFiles() throws {
        let file = try folder.file("report.txt", "1")
        // The disk of a Mac cannot hold both names. The simulator denies that the second file exists, but then
        // refuses to create it.
        guard (try? folder.file("Report.txt", "2")) != nil, try folder.names().count == 2 else { return }
        #expect(throws: StorageError.nameTaken("Report.txt")) { try FileOperations.rename(file, to: "Report.txt") }
        #expect(try folder.names() == ["Report.txt", "report.txt"])
        #expect(try folder.content("report.txt") == "1")
        #expect(try folder.content("Report.txt") == "2")
    }

    @Test func reportsAMissingFile() {
        let missing = folder.url.appendingPathComponent("missing.txt")
        #expect(throws: StorageError.notFound("missing.txt")) { try FileOperations.move(missing, into: folder.url) }
        #expect(throws: StorageError.notFound("missing.txt")) { try FileOperations.remove(missing) }
        #expect(throws: StorageError.notFound("missing.txt")) { try FileOperations.rename(missing, to: "b.txt") }
    }

    @Test(arguments: [
        StorageError.notFound("보고서"), .invalidName, .nameTooLong, .nameTaken("보고서"), .movesIntoItself("보고서"),
        .noAccess("보고서"), .noSpace, .incomplete("보고서"), .changed("보고서"), .tagsUnavailable,
        .searchUnavailable, .failed("보고서"),
    ])
    func everyErrorHasAMessage(error: StorageError) {
        #expect(error.localizedDescription == error.errorDescription)
        #expect(error.localizedDescription.hasSuffix("."))
    }

    @Test func translatesErrorsOfTheSystem() {
        #expect(StorageError(CocoaError(.fileWriteOutOfSpace), name: "a") == .noSpace)
        #expect(StorageError(CocoaError(.fileWriteNoPermission), name: "a") == .noAccess("a"))
        #expect(StorageError(CocoaError(.fileReadCorruptFile), name: "a") == .failed("a"))
        #expect(StorageError(StorageError.noSpace, name: "a") == .noSpace)
        let error = CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "/folder/보고서.txt"])
        #expect(StorageError(error) == .notFound("보고서.txt"))
    }
}
