import Foundation
import Testing
@testable import FormsCore

struct FormTests {
    @Test func movesWhatPeopleSee() {
        var form = Form(questions: ["a", "b", "c", "d"].map { FormQuestion(.text, title: $0) })
        form.remove(form.questions[1].id, keepsAnswers: true)
        #expect(form.questions.map(\.title) == ["a", "c", "d"])
        form.move([0], to: 3)
        #expect(form.questions.map(\.title) == ["c", "d", "a"])
        form.move([1, 2], to: 0)
        #expect(form.questions.map(\.title) == ["d", "a", "c"])
        #expect(form.removedQuestions.map(\.title) == ["b"])
        form.move([7], to: 0)
        #expect(form.allQuestions.count == 4)
        form.restore(form.removedQuestions[0].id)
        #expect(form.questions.count == 4)
        form.remove(form.questions[0].id, keepsAnswers: false)
        #expect(form.allQuestions.count == 3)
    }

    @Test func keepsOptionsThatSomebodyHasChosen() {
        var question = FormQuestion(.choice, options: ["Yes", "No"])
        let yes = question.options[0].id
        question.renameOption(yes, to: "Hawa")
        question.addOption("Belki")
        #expect(question.options.map(\.title) == ["Hawa", "No", "Belki"])
        question.removeOption(yes, keepsAnswers: true)
        question.removeOption(question.options[0].id, keepsAnswers: false)
        #expect(question.options.map(\.title) == ["Belki"])
        #expect(question.allOptions.map(\.title) == ["Hawa", "Belki"])
    }

    @Test func hasLimits() {
        var form = Form(), question = FormQuestion(.choice)
        for _ in 0..<(Form.mostQuestions + 5) { form.add(FormQuestion(.text)) }
        for _ in 0..<(Form.mostOptions + 5) { question.addOption() }
        #expect(form.questions.count == Form.mostQuestions && question.options.count == Form.mostOptions)
    }

    /// A file with more questions could not be opened again.
    @Test func bringsNothingBackIntoAFullForm() {
        var form = Form()
        for _ in 0..<Form.mostQuestions { form.add(FormQuestion(.text)) }
        let old = form.questions[0].id
        form.remove(old, keepsAnswers: true)
        form.add(FormQuestion(.text))
        form.restore(old)
        #expect(form.questions.count == Form.mostQuestions && form.removedQuestions.map(\.id) == [old])
    }

    // MARK: Answers

    @Test func remembersOnlyRealAnswers() {
        let id = UUID()
        var response = FormResponse()
        response[id].text = "  \n"
        #expect(response.answers.isEmpty)
        response[id].text = "Aşgabat"
        response[UUID()].rating = 3
        response[id].text += ", 부산"
        #expect(response.answers.count == 2 && response[id].text == "Aşgabat, 부산")
        response[id] = FormAnswer(id)
        #expect(response.answers.count == 1 && response[id].isEmpty)
    }

    @Test(arguments: FormQuestion.Kind.allCases) func asksForWhatIsRequired(kind: FormQuestion.Kind) {
        let question = FormQuestion(kind, options: ["One"], isRequired: true), form = Form(questions: [question])
        var response = FormResponse()
        #expect(form.problems(in: response) == [question.id: .missing])
        // Something that belongs to another kind of question is no answer.
        response[question.id].text = kind == .text ? "" : "words"
        response[question.id].rating = kind == .rating ? nil : 1
        #expect(form.problems(in: response) == [question.id: .missing])
        switch kind {
        case .text: response[question.id].text = "words"
        case .choice: response[question.id].options = [question.options[0].id]
        case .rating: response[question.id].rating = 4
        case .signature, .file: response[question.id].files = [FormAttachment(name: "a.png", size: 1)]
        }
        #expect(form.problems(in: response).isEmpty)
    }

    @Test func acceptsAnOwnAnswerOnlyWhereItIsAllowed() {
        var question = FormQuestion(.choice, options: ["One"], isRequired: true)
        var response = FormResponse()
        response[question.id].text = "Another one"
        #expect(Form(questions: [question]).problems(in: response).count == 1)
        question.allowsOther = true
        #expect(Form(questions: [question]).problems(in: response).isEmpty)
    }

    @Test func refusesAnswersThatAreTooLarge() {
        let words = FormQuestion(.text), files = FormQuestion(.file), form = Form(questions: [words, files])
        var response = FormResponse()
        response[words.id].text = String(repeating: "a", count: 10_001)
        response[files.id].files = (0..<11).map { FormAttachment(name: "\($0)", size: 1) }
        let problems = form.problems(in: response)
        #expect(problems == [words.id: .tooLong(limit: 10_000), files.id: .tooManyFiles(limit: 10)])
        #expect(problems.values.allSatisfy { !$0.text.isEmpty } && !FormProblem.missing.text.isEmpty)
    }
}
