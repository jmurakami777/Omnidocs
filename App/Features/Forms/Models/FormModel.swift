import FormsCore
import Foundation
import Observation
import StorageCore

/// A form with all answers, and the copy that it lives in.
struct FormStore: Sendable {
    let file: FormFile
    let copy: TemporaryCopy

    /// The copy stays until the work is done.
    func read<Value>(_ work: (FormFile) throws -> Value) rethrows -> Value {
        try withExtendedLifetime(copy) { try work(file) }
    }
}

/// A form on the screen: its questions, the answers of the person who has the device at the moment, and all answers
/// so far.
@MainActor
@Observable
final class FormModel {
    enum Phase: Equatable {
        case opening, ready
        case failed(String)
    }

    enum Page: CaseIterable {
        case questions, fill, answers
    }

    let file: DocumentFile
    private(set) var phase = Phase.opening
    var page = Page.questions
    private(set) var form = Form()
    /// The oldest one first.
    private(set) var responses: [FormResponse] = []

    /// What the person in front of the screen has answered so far.
    private(set) var draft = FormResponse()
    /// Only after the first try to send it.
    private(set) var problems: [FormQuestion.ID: FormProblem] = [:]
    private(set) var isSending = false
    /// Shown until the next person begins.
    private(set) var isSent = false

    /// The files of the draft.
    @ObservationIgnored private var contents: [FormAttachment.ID: Data] = [:]
    @ObservationIgnored private var stored: FormStore?
    @ObservationIgnored private var storing: Task<Bool, Never>?

    init(file: DocumentFile) {
        self.file = file
        file.source = self
    }

    func open() async {
        guard stored == nil else { return }
        phase = .opening
        do {
            let copy = try await file.makeCopy(), url = try copy.file()
            let stored = try await file.jobs.run("Opening \"\(file.name)\"") { _ in try FormFile(url) }
            self.stored = FormStore(file: stored, copy: copy)
            (form, responses) = (stored.form, stored.responses)
            page = form.questions.isEmpty ? .questions : .fill
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The form as it is on the screen, with all answers.
    var shown: FormStore? { stored.map { FormStore(file: $0.file.with(form), copy: $0.copy) } }

    // MARK: Questions

    /// Everything about the questions goes through here.
    func edit(_ change: (inout Form) -> Void) {
        var changed = form
        change(&changed)
        guard changed != form else { return }
        form = changed
        // An answer to something that is no longer there would come as a surprise.
        for answer in draft.answers {
            guard let question = form.question(answer.question), !question.isRemoved else {
                draft[answer.question] = FormAnswer(answer.question)
                continue
            }
            draft[answer.question].options.removeAll { id in !question.options.contains { $0.id == id } }
        }
        problems = [:]
        file.noteChange()
    }

    func remove(_ question: FormQuestion.ID) {
        let keepsAnswers = responses.contains { !$0[question].isEmpty }
        edit { $0.remove(question, keepsAnswers: keepsAnswers) }
    }

    func remove(_ option: FormOption.ID, of question: FormQuestion.ID) {
        let keepsAnswers = responses.contains { $0[question].options.contains(option) }
        edit { $0.change(question) { $0.removeOption(option, keepsAnswers: keepsAnswers) } }
    }

    /// Why nobody can answer the questions yet. Nil when everything is fine.
    var gap: String? {
        if form.questions.isEmpty { return "This form has no questions yet." }
        let empty = form.questions.firstIndex { $0.kind == .choice && $0.options.isEmpty && !$0.allowsOther }
        return empty.map { "\(form.questions[$0].title(number: $0 + 1)) has nothing to choose from." }
    }

    // MARK: Answering

    func answer(_ question: FormQuestion.ID, _ change: (inout FormAnswer) -> Void) {
        guard !isSending else { return }
        var answer = draft[question]
        change(&answer)
        guard answer != draft[question] else { return }
        draft[question] = answer
        // A mark disappears as soon as its reason is gone, and no new ones come up while somebody writes.
        if problems[question] != nil { problems[question] = form.problems(in: draft)[question] }
        let kept = Set(draft.files.map(\.id))
        contents = contents.filter { kept.contains($0.key) }
    }

    /// Touches an option of a choice. A second touch takes it back.
    func choose(_ option: FormOption.ID, in question: FormQuestion) {
        answer(question.id) { answer in
            if answer.options.contains(option) {
                answer.options.removeAll { $0 == option }
            } else if question.allowsSeveral {
                answer.options.append(option)
            } else {
                (answer.options, answer.text) = ([option], "")
            }
        }
    }

    /// An answer that is not in the list.
    func write(_ text: String, instead question: FormQuestion) {
        answer(question.id) { answer in
            answer.text = text
            if !question.allowsSeveral, !text.isEmpty { answer.options = [] }
        }
    }

    /// - Parameter replaces: there can only be one, as with a signature.
    func attach(_ data: Data, named name: String, to question: FormQuestion.ID, replaces: Bool = false) {
        if data.count > Form.largestFile {
            file.problem = FormError.fileTooLarge(name).localizedDescription
            return
        }
        let attachment = FormAttachment(name: name, size: data.count)
        contents[attachment.id] = data
        answer(question) { $0.files = replaces ? [attachment] : $0.files + [attachment] }
    }

    /// Adds a file from another app.
    func attach(_ url: URL, to question: FormQuestion.ID) async {
        let person = draft.id, library = file.library, name = url.lastPathComponent
        let data = await file.attempt {
            try await file.jobs.run("Adding \"\(name)\"") { _ in
                let copy = try await TemporaryCopy { [try await library.fetch(url, into: $0)] }
                return try withExtendedLifetime(copy) {
                    let file = try copy.file()
                    let size = try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
                    guard size <= Form.largestFile else { throw FormError.fileTooLarge(name) }
                    return try Data(contentsOf: file)
                }
            }
        }
        // The next person may have begun in the meantime.
        if let data, draft.id == person { attach(data, named: name, to: question) }
    }

    func content(of attachment: FormAttachment) -> Data? { contents[attachment.id] }

    /// Keeps the answers and saves them at once.
    /// - Returns: the first question that still needs something.
    @discardableResult
    func send() async -> FormQuestion.ID? {
        guard !isSending, stored != nil else { return nil }
        problems = form.problems(in: draft)
        if let first = form.questions.first(where: { problems[$0.id] != nil }) { return first.id }
        if draft.answers.isEmpty {
            file.problem = "There are no answers yet."
            return nil
        }
        isSending = true
        defer { isSending = false }
        let response = FormResponse(answers: draft.answers), contents = contents
        let isKept = await store { try $0.adding(response, files: contents) }
        guard isKept else { return nil }
        reset()
        isSent = true
        // The answers are safe in the copy. The file may be out of reach for the moment.
        await file.saveQuietly()
        return nil
    }

    /// Makes room for the next person.
    func reset() {
        (draft, contents, problems, isSent) = (FormResponse(), [:], [:], false)
    }

    // MARK: Answers

    func delete(_ ids: Set<FormResponse.ID>) async {
        await store { $0.removing(ids) }
    }

    /// A file of an answer, to look at.
    func open(_ attachment: FormAttachment) async -> TemporaryCopy? {
        guard let stored else { return nil }
        return await file.attempt {
            try await file.jobs.run("Opening \"\(attachment.name)\"") { _ in
                try await TemporaryCopy { folder in
                    let url = folder.appendingPathComponent(FormExport.harmless(attachment.name))
                    try stored.read { try $0.data(of: attachment) }.write(to: url)
                    return [url]
                }
            }
        }
    }

    /// One change after the other. Two at once would both start from the same answers, and one would get lost.
    @discardableResult
    private func store(_ change: @escaping @Sendable (FormFile) throws -> FormFile) async -> Bool {
        while let storing { _ = await storing.value }
        let task = Task {
            defer { storing = nil }
            return await write(change)
        }
        storing = task
        return await task.value
    }

    /// Writes a new copy and works with it from now on. The old one stays until nobody needs it any more.
    private func write(_ change: @escaping @Sendable (FormFile) throws -> FormFile) async -> Bool {
        guard let stored else { return false }
        let name = file.name
        let result = await file.attempt {
            try await file.jobs.run("Keeping the answers") { _ in
                try await TemporaryCopy.make { folder in
                    let url = folder.appendingPathComponent(name)
                    return ([url], try stored.read { try change($0).write(to: url) })
                }
            }
        }
        guard let (copy, form) = result else { return false }
        (self.stored, responses) = (FormStore(file: form, copy: copy), form.responses)
        file.noteChange()
        return true
    }
}

extension FormModel: DocumentSource {
    /// Everything is known at once.
    func catchUp() async {}

    func writer() -> DocumentFile.Writer? {
        guard let shown else { return nil }
        return { target in _ = try shown.read { try $0.write(to: target) } }
    }
}
