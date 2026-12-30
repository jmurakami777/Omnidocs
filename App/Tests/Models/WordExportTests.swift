import Foundation
@testable import OmniDocs
import StorageCore
import Testing
import WordCore

@MainActor
struct WordExportTests {
    /// Writes what it has got instead of printing it.
    private final class TestPrinter: WordPrinting {
        var error: CocoaError?

        func text(of file: WordFile) async throws -> String {
            if let error { throw error }
            return String(decoding: try file.page(), as: UTF8.self)
        }

        func printPDF(
            of file: WordFile, named title: String, to target: URL, _ progress: ProgressHandler
        ) async throws {
            try Data(try await (title + "\n" + text(of: file)).utf8).write(to: target)
        }
    }

    @Test func exportsWhatIsOnTheScreen() async throws {
        let test = try await TestLibrary(), page = TestWordPage(), printer = TestPrinter()
        try test.word("Şertnama.docx", "Salam")
        let model = try test.wordModel("Şertnama.docx")
        await model.open(in: page)
        try page.write("Täze setir", isKnown: false)
        await model.export(as: .txt, with: printer)
        #expect(model.file.problem == nil && model.file.notice?.contains("Şertnama.txt") == true)
        let text = try test.text("Şertnama.txt")
        #expect(text.contains("Salam") && text.contains("Täze setir"))
        await model.export(as: .pdf, with: printer)
        #expect(try test.text("Şertnama.pdf").hasPrefix("Şertnama\n"))
        // The file itself is as it was.
        #expect(try !test.word("Şertnama.docx").shows("Täze setir"))

        printer.error = CocoaError(.fileWriteUnknown)
        await model.export(as: .txt, with: printer)
        #expect(model.file.problem != nil)
        #expect(try await test.names() == ["Şertnama.docx", "Şertnama.pdf", "Şertnama.txt"])
    }

    // MARK: Sheets of paper

    private static func section(_ change: (inout WordSection) -> Void = { _ in }) -> WordSection {
        var section = WordSection()
        section.margins = [
            WordMargin.Kind(.header, .all): 0, WordMargin.Kind(.header, .first): 1, WordMargin.Kind(.header, .even): 2,
            WordMargin.Kind(.footer, .all): 3,
        ]
        change(&section)
        return section
    }

    @Test func choosesHeadersAndNumbers() {
        let sections = [Self.section { $0.hasFirstPage = true }, Self.section { $0.firstNumber = 7 }]
        let plan = WordPrintPlan(pieces: [0, nil], sections: sections, hasEvenPages: true)
        let sheets = plan.sheets([3, 2])
        #expect(sheets.map(\.number) == [1, 2, 3, 7, 8])
        // The first page of the first section has no footer, and pages with even numbers have none either.
        #expect(sheets.map(\.margins) == [[1], [2], [0, 3], [0, 3], [2]])
        #expect(sheets.map(\.index) == [0, 1, 2, 0, 1])

        let simple = WordPrintPlan(pieces: [nil], sections: [Self.section()], hasEvenPages: false)
        #expect(simple.sheets([2]).map(\.margins) == [[0, 3], [0, 3]])
        #expect(simple.margins(of: simple.parts[0]).values.sorted() == [0, 3])
    }

    @Test func joinsSectionsOnTheSameSheet() {
        let sections = [
            Self.section { $0.left = 50 }, Self.section { $0.isContinuous = true },
            Self.section { ($0.isContinuous, $0.width, $0.height) = (true, 842, 595) },
        ]
        let plan = WordPrintPlan(pieces: [0, 1, nil], sections: sections, hasEvenPages: false)
        #expect(plan.parts.map(\.first) == [0, 2] && plan.parts.map(\.last) == [1, 2])
        #expect(plan.parts[0].section.left == 50 && plan.parts[1].section.width == 842)
    }

    @Test func highHeadersPushTheTextAway() {
        let plan = WordPrintPlan(pieces: [nil], sections: [Self.section { $0.width = 600 }], hasEvenPages: false)
        let part = plan.parts[0], height = part.section.height
        let usual = plan.text(of: part, heights: [0: 20, 3: 20])
        #expect(usual == WordPrintPlan.Area(x: 72, y: 72, width: 456, height: height - 144))
        let pushed = plan.text(of: part, heights: [0: 100, 1: 500, 3: 60])
        #expect(abs(pushed.y - 135.4) < 0.01 && abs(pushed.height - (height - 135.4 - 95.4)) < 0.01)
        #expect(plan.area(of: 0, height: 20, in: part).y == 35.4)
        #expect(abs(plan.area(of: 3, height: 20, in: part).y - (height - 55.4)) < 0.01)
    }
}
