import Foundation
@testable import OmniDocs
import StorageCore
import Testing

struct FileItemTextTests {
    @Test func describesAFile() {
        let item = FileItem(
            path: FilePath(.workspace, ["Отчёт.pdf"]), kind: .pdf, size: 2_000_000, modified: .now,
            isDownloaded: false,
            marks: FileMarks(isFavourite: true, tags: [StorageCore.Tag(id: 1, name: "Möhüm", color: .red)])
        )
        #expect(item.sizeText.contains("2"))
        #expect(item.shortDetail == item.sizeText + " · " + item.shortDateText)

        let expected = ["Отчёт.pdf", item.sizeText, item.dateText, "Favourite", "Tags: Möhüm", "Not downloaded"]
        #expect(item.spokenDescription == expected.joined(separator: ", "))
    }

    /// A narrow line has room for one of the two.
    @Test func showsTheTimeOnlyForToday() throws {
        let morning = Calendar.current.startOfDay(for: .now)
        let yesterday = try #require(Calendar.current.date(byAdding: .hour, value: -1, to: morning))
        let path = FilePath(.workspace, ["Отчёт.pdf"])

        let new = FileItem(path: path, kind: .pdf, modified: morning)
        #expect(new.shortDateText == morning.formatted(date: .omitted, time: .shortened))
        let old = FileItem(path: path, kind: .pdf, modified: yesterday)
        #expect(old.shortDateText == yesterday.formatted(date: .abbreviated, time: .omitted))
    }

    /// Counting everything inside a folder can take long, so its size stays empty.
    @Test func describesAFolder() {
        let folder = FileItem(path: FilePath(.workspace, ["Şertnamalar"]), kind: .folder, size: 96)
        #expect(folder.sizeText.isEmpty)
        #expect(folder.shortDetail.isEmpty)
        #expect(folder.spokenDescription == "Şertnamalar, Folder")
    }
}
