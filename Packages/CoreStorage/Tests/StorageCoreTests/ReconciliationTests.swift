import Foundation
import StorageCore
import Testing

struct ReconciliationTests {
    private static let created = Date(timeIntervalSince1970: 1_000)

    private func path(_ string: String) -> FilePath {
        FilePath(.workspace, string: string)
    }

    private func known(_ string: String, number: UInt64) -> KnownFile {
        KnownFile(id: 1, path: path(string), number: number, created: Self.created)
    }

    private func entry(_ name: String, number: UInt64, created: Date? = created) -> FolderEntry {
        FolderEntry(name: name, isFolder: false, created: created, number: number)
    }

    @Test func anUntouchedFileNeedsNothing() {
        let scan = Scan(files: [path("a.txt"): entry("a.txt", number: 5)])
        let result = Reconciliation(known: [known("a.txt", number: 5)], scan: scan)
        #expect(result == Reconciliation(known: [], scan: scan))
    }

    @Test func findsAMovedFile() {
        let scan = Scan(files: [path("x/b.txt"): entry("b.txt", number: 5)])
        let result = Reconciliation(known: [known("a.txt", number: 5)], scan: scan)
        #expect(result.moved == [1: path("x/b.txt")])
        #expect(result.missing.isEmpty)
    }

    @Test func aNewVersionKeepsItsMarks() {
        let new = entry("a.txt", number: 9, created: Self.created + 500)
        let result = Reconciliation(known: [known("a.txt", number: 5)], scan: Scan(files: [path("a.txt"): new]))
        #expect(result.replaced == [1: new])
        #expect(result.moved.isEmpty)
        #expect(result.missing.isEmpty)
    }

    @Test func aReusedNumberIsAnotherFile() {
        let other = entry("b.txt", number: 5, created: Self.created + 500)
        let result = Reconciliation(known: [known("a.txt", number: 5)], scan: Scan(files: [path("b.txt"): other]))
        #expect(result.moved.isEmpty)
        #expect(result.missing == [1])
    }

    @Test func anIncompleteScanProvesNothing() {
        let result = Reconciliation(known: [known("a.txt", number: 5)], scan: Scan(files: [:], isComplete: false))
        #expect(result.missing.isEmpty)
        #expect(Reconciliation(known: [known("a.txt", number: 5)], scan: Scan(files: [:])).missing == [1])
    }

    @Test func aFileThatIsMissingOnceIsNotGone() {
        let files = [known("a.txt", number: 5)]
        let empty = Reconciliation(known: files, scan: Scan(files: [:]))
        let found = Reconciliation(known: files, scan: Scan(files: [path("x/a.txt"): entry("a.txt", number: 5)]))
        #expect(empty.confirmed(by: found) == found)
        #expect(found.confirmed(by: empty).missing.isEmpty)
        #expect(empty.confirmed(by: empty).missing == [1])
    }

    @Test(arguments: [true, false])
    func twoFilesCannotBecomeOne(isComplete: Bool) {
        let scan = Scan(files: [path("b.txt"): entry("b.txt", number: 5)], isComplete: isComplete)
        let files = [
            KnownFile(id: 1, path: path("a.txt"), number: 5, created: Self.created),
            KnownFile(id: 2, path: path("b.txt"), number: 6, created: Self.created),
        ]
        let result = Reconciliation(known: files, scan: scan)
        #expect(result.moved == [1: path("b.txt")])
        #expect(result.replaced.isEmpty)
        #expect(result.displaced == [2])
    }
}
