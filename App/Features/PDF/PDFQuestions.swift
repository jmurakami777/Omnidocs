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
        // It closes only through its buttons, and each button gives an answer.
        let shownPassword = Binding { password } set: { _ in }
        return content
            .sheet(item: shownPassword) { password in
                PasswordSheet(explanation: password.explanation, isWrong: password.isWrong) { typed in
                    questions.answer(typed.map(PDFAnswer.password))
                }
            }
            .choice(choice) { questions.answer($0) }
    }

    private var password: Password? {
        guard isActive, case .password(let file, let isForChanges, let isWrong) = questions.question else { return nil }
        let explanation = isForChanges
            ? "The author of \"\(file)\" does not allow this to everybody. Enter the password for changes."
            : "\"\(file)\" is protected. OmniDocs remembers the password only while the file is open."
        return Password(explanation: explanation, isWrong: isWrong)
    }

    private var choice: Choice<PDFAnswer>? { isActive ? questions.question.flatMap(Choice<PDFAnswer>.about) : nil }
}

extension Choice where Answer == PDFAnswer {
    /// Nil for a question that needs more than a button.
    fileprivate static func about(_ question: PDFQuestion) -> Choice? {
        switch question {
        case .password: nil
        case .savedElsewhere: Choice<DocumentFile.Answer>(.savedElsewhere).map(PDFAnswer.init)
        case .cannotSave(let reason): Choice<DocumentFile.Answer>(.cannotSave(reason)).map(PDFAnswer.init)
        case .signed:
            Choice(
                title: "This file is signed", message: """
                    A digital signature proves that nothing was changed, so any change makes it invalid. In a copy you \
                    can work without touching the signed file.
                    """,
                options: [
                    Option(title: "Work in a copy", answer: .copy),
                    Option(title: "Change this file", answer: .goOn, role: .destructive),
                ]
            )
        case .covers(let count):
            Choice(
                title: "Nothing is blacked out yet", message: """
                    \(count == 1 ? "One area is" : "\(count) areas are") only marked. Everything under the marks is \
                    still in the file, and the marks are not saved.
                    """,
                options: [Option(title: "Close anyway", answer: .giveUp, role: .destructive)]
            )
        case .flatten(let flattening):
            Choice(
                title: flattening == .fields ? "Make the answers permanent?" : "Make everything permanent?",
                message: flattening == .fields
                    ? "The answers become a part of the pages. Nobody can fill in this form any more."
                    : "Marks, notes and answers become a part of the pages. Nobody can move or change them any more.",
                options: [Option(title: "Make permanent", answer: .goOn)]
            )
        case .revert:
            Choice(
                title: "Go back to the file as you opened it?",
                message: "All your changes since then disappear from the pages. \"Undo\" brings them back.",
                options: [Option(title: "Go back", answer: .goOn, role: .destructive)]
            )
        }
    }
}

extension PDFAnswer {
    fileprivate init(_ answer: DocumentFile.Answer) {
        switch answer {
        case .goOn: self = .goOn
        case .copy: self = .copy
        case .tryAgain: self = .tryAgain
        case .giveUp: self = .giveUp
        }
    }
}
