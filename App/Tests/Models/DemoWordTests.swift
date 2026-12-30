#if DEBUG
import FormsCore
import Foundation
import Testing
import WordCore
@testable import OmniDocs

/// The screen tests rely on these files, and only a Mac can run them.
struct DemoWordTests {
    @Test func demoFormCanBeOpened() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        try DemoSurvey.write(to: url)
        let file = try FormFile(url)
        #expect(Set(file.form.questions.map(\.kind)).count == 5 && file.responses.count == 1)
    }

    @Test func demoReportHasWhatTheScreenTestsLookFor() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "Report.docx")
        try DemoWord.write(to: url)
        if let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            try? FileManager.default.copyItem(at: url, to: URL(filePath: place).appending(path: "word-demo.docx"))
        }

        let file = try WordFile(url)
        #expect(file.comments.map(\.text) == ["Please check this sentence."])
        let headings = Dictionary(uniqueKeysWithValues: file.paragraphStyles.map { ($0.id, $0.heading) })
        let page = try JSONDecoder().decode(Page.self, from: try file.page())
        let levels = page.blocks.compactMap { block in block.attrs?.style.flatMap { headings[$0] ?? nil } }
        #expect(levels == [1, 2, 2])
        let text = String(decoding: try file.page(), as: UTF8.self)
        #expect(text.components(separatedBy: "The date of the meeting").count == 31)
        #expect(text.contains("The second point") && text.contains("Travel"))
    }

    private struct Page: Decodable {
        struct Block: Decodable {
            struct Attributes: Decodable { let style: String? }
            let attrs: Attributes?
        }
        let blocks: [Block]
    }
}
#endif
