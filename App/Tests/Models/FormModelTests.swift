import FormsCore
import Foundation
import SheetCore
import StorageCore
import Testing
@testable import OmniDocs

@MainActor
struct FormModelTests {
    private let test: TestLibrary
    private let name = FormQuestion(.text, title: "Adyňyz – Имя – 이름", isRequired: true)
    private let food = FormQuestion(.choice, title: "Food", options: ["Et", "Рыба"])
    private let paper = FormQuestion(.file, title: "Papers")

    init() async throws { test = try await TestLibrary() }

    private var url: URL { test.folder.url.appendingPathComponent("Documents/Sorag.omniform") }

    private func open() async throws -> FormModel {
        if !FileManager.default.fileExists(atPath: url.path) {
            try FormFile(Form(title: "Sorag", questions: [name, food, paper])).write(to: url)
        }
        let file = DocumentFile(
            path: FilePath(.workspace, ["Sorag.omniform"]), folder: FilePath(), library: test.library,
            jobs: JobCenter(), questions: Prompt(pause: .zero)
        )
        let model = FormModel(file: file)
        await model.open()
        try #require(model.phase == .ready)
        return model
    }

    /// The form as it is on the disk now.
    private func saved() throws -> FormFile { try FormFile(url) }

    // MARK: Hub

    @Test func hubMakesAForm() async throws {
        let hub = try test.hub()
        await hub.createForm(named: "Опрос 설문", in: FilePath())
        #expect(hub.problem == nil)
        let model = try #require(hub.document?.form)
        #expect(model.file.name == "Опрос 설문.omniform")
        await model.open()
        #expect(model.phase == .ready && model.page == .questions && model.form.title == "Опрос 설문")
        #expect(await hub.document?.close() == true)
    }

    @Test func explainsWhatItCannotOpen() async throws {
        try test.file("Sorag.omniform", "Salam")
        let file = DocumentFile(
            path: FilePath(.workspace, ["Sorag.omniform"]), folder: FilePath(), library: test.library, jobs: JobCenter()
        )
        let model = FormModel(file: file)
        await model.open()
        guard case .failed(let reason) = model.phase else { return #expect(Bool(false), "\(model.phase)") }
        #expect(!reason.isEmpty && model.writer() == nil && model.shown == nil)
        #expect(await model.send() == nil)
        await model.delete([])
        #expect(await model.file.close())
    }

    // MARK: Questions

    @Test func changesTheQuestions() async throws {
        let model = try await open()
        #expect(model.page == .fill && model.gap == nil && !model.file.hasUnsavedChanges)
        model.edit { $0.title = "Sorag" }
        #expect(!model.file.hasUnsavedChanges)
        model.edit { $0.add(FormQuestion(.choice)) }
        #expect(model.gap == "Question 4 has nothing to choose from.")
        model.remove(model.form.questions[3].id)
        #expect(model.form.allQuestions.count == 3)
        model.edit { $0.explanation = "Bir mysal" }
        #expect(await model.file.close())
        #expect(try saved().form.explanation == "Bir mysal")
    }

    @Test func asksForQuestionsFirst() async throws {
        try FormFile(Form()).write(to: url)
        let model = try await open()
        #expect(model.page == .questions && model.gap != nil)
    }

    @Test func keepsWhatSomebodyHasAnswered() async throws {
        let model = try await open()
        model.answer(name.id) { $0.text = "Öwezow" }
        model.answer(food.id) { $0.options = [food.options[0].id] }
        await model.send()
        model.remove(food.options[0].id, of: food.id)
        model.remove(food.options[1].id, of: food.id)
        #expect(model.form.question(food.id)?.allOptions.map(\.title) == ["Et"])
        #expect(model.form.question(food.id)?.options.isEmpty == true)
        model.remove(food.id)
        model.remove(paper.id)
        #expect(model.form.questions.map(\.id) == [name.id] && model.form.allQuestions.count == 2)
    }

    /// Somebody changes the form while an answer is half finished.
    @Test func draftFollowsTheQuestions() async throws {
        let model = try await open()
        model.answer(name.id) { $0.text = "Öwezow" }
        model.answer(food.id) { $0.options = food.options.map(\.id) }
        model.remove(food.options[0].id, of: food.id)
        #expect(model.draft[food.id].options == [food.options[1].id])
        model.remove(name.id)
        #expect(model.draft[name.id].isEmpty)
    }

    // MARK: Answers

    @Test func sendsAnswers() async throws {
        let model = try await open()
        #expect(await model.send() == name.id)
        #expect(model.problems == [name.id: .missing] && !model.isSent)
        model.answer(name.id) { $0.text = "홍길동" }
        #expect(model.problems.isEmpty)
        model.attach(Data([1, 2]), named: "Şertnama.pdf", to: paper.id)
        model.attach(Data([3]), named: "b.txt", to: paper.id)
        let second = try #require(model.draft[paper.id].files.last)
        #expect(model.content(of: second) == Data([3]))
        model.answer(paper.id) { $0.files.removeLast() }
        #expect(model.content(of: second) == nil)
        #expect(await model.send() == nil)
        #expect(model.isSent && model.draft.answers.isEmpty && model.responses.count == 1)

        // Saved without anybody closing the form.
        #expect(!model.file.hasUnsavedChanges)
        let response = try #require(try saved().responses.first)
        #expect(response[name.id].text == "홍길동")
        #expect(try saved().data(of: response.files[0]) == Data([1, 2]))
        let copy = try #require(await model.open(response.files[0]))
        #expect(try Data(contentsOf: copy.file()) == Data([1, 2]))
        #expect(try copy.file().lastPathComponent == "Şertnama.pdf")

        model.reset()
        #expect(!model.isSent)
        #expect(await model.send() == name.id)
    }

    @Test func choosesOneOrSeveral() async throws {
        let model = try await open(), ids = food.options.map(\.id)
        model.edit { $0.change(food.id) { $0.allowsOther = true } }
        var question: FormQuestion { get throws { try #require(model.form.question(food.id)) } }
        model.choose(ids[0], in: try question)
        model.choose(ids[1], in: try question)
        #expect(model.draft[food.id].options == [ids[1]])
        model.write("Balyk", instead: try question)
        #expect(model.draft[food.id].options.isEmpty && model.draft[food.id].text == "Balyk")
        model.choose(ids[1], in: try question)
        #expect(model.draft[food.id].text.isEmpty)
        model.choose(ids[1], in: try question)
        #expect(model.draft[food.id].isEmpty)

        model.edit { $0.change(food.id) { $0.allowsSeveral = true } }
        for id in ids { model.choose(id, in: try question) }
        model.write("Balyk", instead: try question)
        #expect(model.draft[food.id].options == ids && model.draft[food.id].text == "Balyk")
    }

    @Test func refusesEmptyAnswersAndLargeFiles() async throws {
        let model = try await open()
        model.edit { $0.change(name.id) { $0.isRequired = false } }
        #expect(await model.send() == nil)
        #expect(model.file.problem != nil && !model.isSent && model.responses.isEmpty)
        model.file.problem = nil
        model.attach(Data(count: Form.largestFile + 1), named: "film.mov", to: paper.id)
        #expect(model.file.problem?.contains("film.mov") == true && model.draft.files.isEmpty)
        model.attach(Data([1]), named: "a.png", to: paper.id, replaces: true)
        model.attach(Data([2]), named: "b.png", to: paper.id, replaces: true)
        #expect(model.draft.files.map(\.name) == ["b.png"])
    }

    @Test func deletesAnswers() async throws {
        let model = try await open()
        for text in ["One", "Two"] {
            model.answer(name.id) { $0.text = text }
            await model.send()
        }
        let first = try #require(model.responses.first { $0[name.id].text == "One" })
        await model.delete([first.id])
        #expect(await model.file.close())
        #expect(try saved().responses.map { $0[name.id].text } == ["Two"])
    }

    /// Both start from the same answers, but none may get lost.
    @Test func deletesWhileSomebodySends() async throws {
        let model = try await open()
        model.answer(name.id) { $0.text = "One" }
        await model.send()
        let first = try #require(model.responses.first).id
        model.answer(name.id) { $0.text = "Two" }
        async let sent = model.send()
        async let deleted: Void = model.delete([first])
        _ = await (sent, deleted)
        #expect(model.responses.map { $0[name.id].text } == ["Two"])
    }

    @Test func addsFilesOfOtherApps() async throws {
        let model = try await open()
        let url = test.folder.url.appendingPathComponent("Şertnama.txt")
        try "Salam".write(to: url, atomically: true, encoding: .utf8)
        await model.attach(url, to: paper.id)
        let file = try #require(model.draft[paper.id].files.first)
        #expect(file.name == "Şertnama.txt" && model.content(of: file) == Data("Salam".utf8))
        await model.attach(url.appendingPathExtension("x"), to: paper.id)
        #expect(model.file.problem != nil && model.draft.files.count == 1)
    }

    /// Another app has changed the form. The new answer must not get lost.
    @Test func answersSurviveAConflict() async throws {
        let model = try await open()
        try FileManager.default.removeItem(at: url)
        try FormFile(Form(title: "Another one")).write(to: url)
        model.answer(name.id) { $0.text = "Öwezow" }
        await model.send()
        #expect(model.isSent && model.file.hasUnsavedChanges)
        let answers = model.file.questions.answer(with: [.copy])
        #expect(await model.file.close())
        #expect(await answers.value == [.savedElsewhere])
        #expect(try saved().form.title == "Another one")
        let copy = url.deletingLastPathComponent().appendingPathComponent(model.file.name)
        #expect(try FormFile(copy).responses.count == 1)
    }

    // MARK: Export

    @Test func exportsAnswers() async throws {
        let model = try await open()
        model.answer(name.id) { $0.text = "=Öwezow" }
        model.attach(Data([7]), named: "../a.txt", to: paper.id)
        await model.send()
        await model.export(as: .excel)
        #expect(model.file.problem == nil)
        #expect(model.file.notice?.contains("Sorag - answers.xlsx") == true)
        await model.export(as: .csv(.semicolon))
        #expect(Set(try await test.names()) == [
            "Sorag.omniform", "Sorag - answers.xlsx", "Sorag - answers.csv", "Sorag - files", "Sorag - files 2",
        ])
        #expect(try await test.names("Sorag - files") == ["1-3-1 ..-a.txt"])
        #expect(try test.text("Sorag - answers.csv").contains(";'=Öwezow;"))
    }
}
