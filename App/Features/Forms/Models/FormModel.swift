import FormsCore
import Foundation
import Observation
import StorageCore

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
    /// The form with all answers. It lives in this copy.
    @ObservationIgnored private var stored: FormFile?
    @ObservationIgnored private var copy: TemporaryCopy?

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
            (self.copy, self.stored) = (copy, stored)
            (form, responses) = (stored.form, stored.responses)
            page = form.questions.isEmpty ? .questions : .fill
            phase = .ready
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    /// The form as it is on the screen, with all answers.
    var shown: FormFile? { stored?.with(form) }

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

    func content(of attachment: FormAttachment) -> Data? { contents[attachment.id] }

    /// Keeps the answers and saves them at once.
    /// - Returns: the first question that still needs something.
    @discardableResult
    func send() async -> FormQuestion.ID? {
        guard !isSending, let stored else { return nil }
        problems = form.problems(in: draft)
        if let first = form.questions.first(where: { problems[$0.id] != nil }) { return first.id }
        if draft.answers.isEmpty {
            file.problem = "There are no answers yet."
            return nil
        }
        isSending = true
        defer { isSending = false }
        let response = FormResponse(answers: draft.answers), contents = contents
        let isKept = await store { try stored.adding(response, files: contents) }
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
        guard let stored else { return }
        await store { stored.removing(ids) }
    }

    /// A file of an answer, to look at.
    func open(_ attachment: FormAttachment) async -> TemporaryCopy? {
        guard let stored else { return nil }
        return await file.attempt {
            try await file.jobs.run("Opening \"\(attachment.name)\"") { _ in
                try await TemporaryCopy { folder in
                    let url = folder.appendingPathComponent(FormExport.harmless(attachment.name))
                    try stored.data(of: attachment).write(to: url)
                    return [url]
                }
            }
        }
    }

    /// Writes a new copy and works with it from now on. The old one stays until nobody needs it any more.
    @discardableResult
    private func store(_ change: @escaping @Sendable () throws -> FormFile) async -> Bool {
        let name = file.name
        let result = await file.attempt {
            try await file.jobs.run("Keeping the answers") { _ in
                try await TemporaryCopy.make { folder in
                    let url = folder.appendingPathComponent(name)
                    return ([url], try change().write(to: url))
                }
            }
        }
        guard let (copy, stored) = result else { return false }
        (self.copy, self.stored, responses) = (copy, stored, stored.responses)
        file.noteChange()
        return true
    }
}

extension FormModel: DocumentSource {
    /// Everything is known at once.
    func catchUp() async {}

    func writer() -> DocumentFile.Writer? {
        guard let stored, let copy else { return nil }
        let form = form
        return { target in
            // The copy has to stay until the work is done.
            try withExtendedLifetime(copy) { _ = try stored.with(form).write(to: target) }
        }
    }
}
