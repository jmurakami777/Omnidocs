import SwiftUI

/// A question with some buttons as answers.
struct Choice<Answer> {
    struct Option {
        let title: String
        let answer: Answer
        var role: ButtonRole?
    }

    let title, message: String
    let options: [Option]

    func map<Other>(_ change: (Answer) -> Other) -> Choice<Other> {
        Choice<Other>(title: title, message: message, options: options.map {
            Choice<Other>.Option(title: $0.title, answer: change($0.answer), role: $0.role)
        })
    }
}

extension Choice where Answer == DocumentFile.Answer {
    init(_ question: DocumentFile.Question) {
        switch question {
        case .savedElsewhere:
            title = "Another app has changed this file"
            message = "If you replace it, the changes from the other app are lost. A copy keeps both."
            options = [
                Option(title: "Save as a copy", answer: .copy),
                Option(title: "Replace it", answer: .goOn, role: .destructive),
            ]
        case .cannotSave(let reason):
            title = "Your changes are not saved"
            message = reason
            options = [
                Option(title: "Try again", answer: .tryAgain), Option(title: "Save as a copy", answer: .copy),
                Option(title: "Close without saving", answer: .giveUp, role: .destructive),
            ]
        }
    }
}

extension View {
    /// Closes only through its buttons, and each button gives an answer. "Cancel" gives nil.
    func choice<Answer>(_ choice: Choice<Answer>?, answer: @escaping (Answer?) -> Void) -> some View {
        alert(choice?.title ?? "", isPresented: .constant(choice != nil), presenting: choice) { choice in
            ForEach(choice.options, id: \.title) { option in
                Button(option.title, role: option.role) { answer(option.answer) }
            }
            Button("Cancel", role: .cancel) { answer(nil) }
        } message: { choice in
            Text(choice.message)
        }
    }

    /// Shows what a document has to ask before it can be saved.
    func documentQuestions(_ questions: Prompt<DocumentFile.Question, DocumentFile.Answer>) -> some View {
        choice(questions.question.map { Choice<DocumentFile.Answer>($0) }) { questions.answer($0) }
    }
}
