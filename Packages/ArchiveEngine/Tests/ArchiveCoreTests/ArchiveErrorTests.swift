import ArchiveCore
import Foundation
import Testing

struct ArchiveErrorTests {
    static let all: [ArchiveError] = [
        .cannotOpen, .notAnArchive, .damaged, .passwordRequired, .wrongPassword, .passwordTooLong,
        .unsafePath("../secret.txt"), .unsupported, .tooManyFiles, .noSpace, .cannotWrite,
        .cannotRead("보고서.txt"), .notProtected,
    ]

    /// Without its own text the system would show something like "ArchiveError error 3".
    @Test(arguments: ArchiveErrorTests.all)
    func hasAMessageForTheUser(error: ArchiveError) {
        #expect(error.localizedDescription == error.errorDescription)
        #expect(!error.localizedDescription.contains("ArchiveError"))
    }

    @Test func messagesTellTheErrorsApart() {
        #expect(Set(Self.all.map(\.localizedDescription)).count == Self.all.count)
    }

    @Test func namesTheUnsafeFile() {
        #expect(ArchiveError.unsafePath("../secret.txt").localizedDescription.contains("../secret.txt"))
    }
}
