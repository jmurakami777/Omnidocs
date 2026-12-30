import ArchiveEngine
import CoreStorage
import Foundation
import SlideCore
@testable import OmniDocs
import PDFCore
import SheetCore
import StorageCore
import StorageTestSupport
import Testing

/// A real file storage in a temporary folder.
struct TestLibrary {
    let folder: TemporaryFolder
    let library: Library

    init() async throws {
        folder = try TemporaryFolder()
        library = try await Library.open(
            workspace: folder.url.appendingPathComponent("Documents"),
            support: folder.url.appendingPathComponent("Support")
        )
    }

    func file(_ path: String, _ content: String = "") throws {
        try folder.file("Documents/\(path)", content)
    }

    func url(_ path: String) -> URL { folder.url.appendingPathComponent("Documents/\(path)") }

    func item(_ string: String) async throws -> FileItem {
        let path = FilePath(.workspace, string: string)
        let items = try await library.items(in: path.parent ?? FilePath())
        guard let item = items.first(where: { $0.path == path }) else { throw StorageError.notFound(string) }
        return item
    }

    func text(_ path: String) throws -> String {
        // The other way to read a file leaves out the sign for UTF-8 at its beginning.
        String(decoding: try Data(contentsOf: folder.url.appendingPathComponent("Documents/\(path)")), as: UTF8.self)
    }

    func names(_ folder: String = "") async throws -> [String] {
        try await library.items(in: FilePath(.workspace, string: folder)).map(\.name).sorted()
    }
}

// MARK: Screens

@MainActor
extension TestLibrary {
    /// As if each letter was half as wide as high.
    nonisolated static let sheetMeasure = SheetMeasure { text, look, width in
        let lines = width.map { (Double(text.count) * look.fontSize / 2 / $0).rounded(.up) } ?? 1
        return max(lines, 1) * look.fontSize * 1.3
    } width: { text, look in
        Double(text.count) * look.fontSize / 2
    }

    /// Files made with these only say what they would show.
    nonisolated static let office = OfficeTools(
        sheetMeasure: sheetMeasure, slides: slides, word: { TestWordPrinter() }
    ) { state, _, target, progress in
        try Data(state.book.sheets.map(\.name).joined(separator: "\u{0C}").utf8).write(to: target)
        progress(1)
    } printPictures: { pictures, _, target, progress in
        try Data(pictures.map(\.lastPathComponent).joined(separator: "\u{0C}").utf8).write(to: target)
        progress(1)
    }

    /// The same for slides. A PDF file only says which slides it would have.
    nonisolated static let slides = SlideTools(measure: SlideMeasure { text, size in
        slideHeight(text, size)
    } fit: { text, size in
        min(1, size.height / max(slideHeight(text, size), 1))
    }) { deck, _, target, progress in
        let shown = deck.slides.filter { !$0.isHidden }.map { String($0.id) }
        try Data(shown.joined(separator: " ").utf8).write(to: target)
        progress(1)
    }

    private nonisolated static func slideHeight(_ text: SlideText, _ size: CGSize) -> Double {
        text.paragraphs.reduce(text.insets.top + text.insets.bottom) { height, paragraph in
            let letters = Double(paragraph.runs.reduce(0) { $0 + $1.text.count }), look = paragraph.endLook
            return height + max((letters * look.size / 2 / Double(max(size.width, 1))).rounded(.up), 1) * look.size
        }
    }

    func hub(start: FilePath = FilePath()) throws -> HubModel {
        let jobs = JobCenter()
        let store = try #require(UserDefaults(suiteName: "Tests-\(UUID().uuidString)"))
        return HubModel(
            library: library, tools: Archiver(), pdf: try pdf(jobs: jobs), word: WordPreferences(store: store),
            jobs: jobs, office: Self.office, start: start
        )
    }

    /// - Parameter pause: how long it takes to write a file.
    func pdf(jobs: JobCenter = JobCenter(), pause: Duration = .zero) throws -> PDFContext {
        let test = TestPDF(pause: pause)
        let store = try #require(UserDefaults(suiteName: "Tests-\(UUID().uuidString)"))
        return PDFContext(
            library: library,
            services: PDFServices(tools: test, changer: test, protector: test, measure: PDFEditorTests.measure),
            jobs: jobs, preferences: PDFPreferences(store: store),
            signatures: PDFSignatures(file: folder.url.appendingPathComponent("Signatures.json"))
        )
    }

    /// A file in the app's folder. With `content` it is written first.
    func model(_ name: String, _ content: String? = nil, pause: Duration = .zero) throws -> PDFModel {
        if let content { try file(name, content) }
        let path = FilePath(.workspace, string: name)
        return PDFModel(
            path: path, folder: path.parent ?? FilePath(), context: try pdf(pause: pause),
            search: PDFSearch(pause: .zero), questions: Prompt(pause: .zero)
        )
    }

    /// The same, already on the screen.
    func document(
        _ content: String? = nil, name: String = "a.pdf", password: String? = nil, pause: Duration = .zero
    ) async throws -> PDFModel {
        let model = try model(name, content, pause: pause)
        await model.open()
        if let password { await model.unlock(with: password) }
        #expect(model.phase == .ready)
        return model
    }
}

extension OpenDocument {
    var pdf: PDFModel? { if case .pdf(let model) = self { model } else { nil } }
    var word: WordModel? { if case .word(let model) = self { model } else { nil } }
    var sheet: SheetModel? { if case .sheet(let model) = self { model } else { nil } }
    var slides: SlideModel? { if case .slides(let model) = self { model } else { nil } }
    var form: FormModel? { if case .form(let model) = self { model } else { nil } }
}

@MainActor
extension PDFModel {
    /// The pages of the shown version, without the changes since.
    var pages: [String] { get throws { try TestPDF.Content(try #require(stage).source).pages } }

    /// Adds a note, which is " *text" in a written file.
    func note(_ text: String, on page: Int = 0) async throws {
        try await prepare(for: .marking).answer(.note(PDFPageID(page), PDFPoint(x: 100, y: 100)), with: text)
    }

    /// Marks an area that is to be blacked out.
    func cover(_ page: Int) async throws {
        let editor = try await prepare(for: .editing)
        editor.tool = .blackOut
        editor.draw(from: PDFPoint(x: 10, y: 10), to: PDFPoint(x: 90, y: 30), on: PDFPageID(page))
    }

    /// Makes a new version with other pages.
    func arrange(_ change: (PDFChanges) -> PDFChanges) async throws {
        try await arrange(PDFArrangement(change(try #require(stage).changes)))
    }
}

extension Prompt {
    /// Answers the next questions, and returns them in the end. Nil closes a question.
    func answer(with answers: [Answer?]) -> Task<[Question], Never> {
        Task {
            var asked: [Question] = []
            for answer in answers {
                guard await eventually({ question != nil }), let question else { break }
                asked.append(question)
                self.answer(answer)
            }
            return asked
        }
    }
}

/// Waits for something that happens in the background, but not forever.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<1_000 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
