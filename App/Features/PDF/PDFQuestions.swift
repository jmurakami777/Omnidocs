import SwiftUI

extension View {
    /// Shows what a PDF has to ask. Every screen has questions of its own.
    /// - Parameter isActive: false while another screen lies over this one and asks the same questions.
    func pdfQuestions(_ questions: Prompt<PDFQuestion, PDFAnswer>, isActive: Bool = true) -> some View {
        modifier(PDFQuestions(questions: questions, isActive: isActive))
    }
}

private struct PDFQuestions: ViewModifier {
    private struct Password: Identifiable {
        let explanation: String
        let isWrong: Bool
        var id: String { explanation }
    }

    let questions: Prompt<PDFQuestion, PDFAnswer>
    let isActive: Bool

    func body(content: Content) -> some View {
        // All of them close only through their buttons, and each button gives an answer.
        let shownPassword = Binding { password } set: { _ in }
        let showsChoice = Binding { choice != nil } set: { _ in }
        return content
            .sheet(item: shownPassword) { password in
                PasswordSheet(explanation: password.explanation, isWrong: password.isWrong) { typed in
                    questions.answer(typed.map(PDFAnswer.password))
                }
            }
            .alert(choice?.title ?? "", isPresented: showsChoice, presenting: choice) { choice in
                ForEach(choice.buttons, id: \.title) { button in
                    Button(button.title, role: button.role) { questions.answer(button.answer) }
                }
                Button("Cancel", role: .cancel) { questions.answer(nil) }
            } message: { choice in
                Text(choice.message)
            }
    }

    private var password: Password? {
        guard isActive, case .password(let file, let isForChanges, let isWrong) = questions.question else { return nil }
        let explanation = isForChanges
            ? "The author of \"\(file)\" does not allow this to everybody. Enter the password for changes."
            : "\"\(file)\" is protected. OmniDocs remembers the password only while the file is open."
        return Password(explanation: explanation, isWrong: isWrong)
    }

    private var choice: Choice? { isActive ? questions.question.flatMap(Choice.init) : nil }
}

/// A question with some buttons as answers.
private struct Choice {
    struct Answer {
        let title: String
        let answer: PDFAnswer
        var role: ButtonRole?
    }

    let title, message: String
    let buttons: [Answer]

    /// Nil for a question that needs more than a button.
    init?(_ question: PDFQuestion) {
        switch question {
        case .password: return nil
        case .signed:
            title = "This file is signed"
            message = """
                A digital signature proves that nothing was changed, so any change makes it invalid. In a copy you can \
                work without touching the signed file.
                """
            buttons = [
                Answer(title: "Work in a copy", answer: .copy),
                Answer(title: "Change this file", answer: .goOn, role: .destructive),
            ]
        case .savedElsewhere:
            title = "Another app has changed this file"
            message = "If you replace it, the changes from the other app are lost. A copy keeps both."
            buttons = [
                Answer(title: "Save as a copy", answer: .copy),
                Answer(title: "Replace it", answer: .goOn, role: .destructive),
            ]
        case .cannotSave(let reason):
            title = "Your changes are not saved"
            message = reason
            buttons = [
                Answer(title: "Try again", answer: .tryAgain), Answer(title: "Save as a copy", answer: .copy),
                Answer(title: "Close without saving", answer: .giveUp, role: .destructive),
            ]
        case .covers(let count):
            title = "Nothing is blacked out yet"
            message = """
                \(count == 1 ? "One area is" : "\(count) areas are") only marked. Everything under the marks is still \
                in the file, and the marks are not saved.
                """
            buttons = [Answer(title: "Close anyway", answer: .giveUp, role: .destructive)]
        case .flatten(let flattening):
            title = flattening == .fields ? "Make the answers permanent?" : "Make everything permanent?"
            message = flattening == .fields
                ? "The answers become a part of the pages. Nobody can fill in this form any more."
                : "Marks, notes and answers become a part of the pages. Nobody can move or change them any more."
            buttons = [Answer(title: "Make permanent", answer: .goOn)]
        case .revert:
            title = "Go back to the file as you opened it?"
            message = "All your changes since then disappear from the pages. \"Undo\" brings them back."
            buttons = [Answer(title: "Go back", answer: .goOn, role: .destructive)]
        }
    }
}
