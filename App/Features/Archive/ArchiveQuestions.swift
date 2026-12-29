import ArchiveCore
import SwiftUI

extension View {
    /// Shows what an archive has to ask. There is one of these in each window.
    func archiveQuestions(_ questions: Prompt<ArchiveQuestion, String>) -> some View {
        modifier(ArchiveQuestions(questions: questions))
    }
}

private struct ArchiveQuestions: ViewModifier {
    private struct Password: Identifiable {
        let archive: String
        let isWrong: Bool
        var id: String { archive }
    }

    let questions: Prompt<ArchiveQuestion, String>

    func body(content: Content) -> some View {
        // Both close only through their buttons, and each button gives an answer.
        let shownPassword = Binding { password } set: { _ in }
        let showsWarning = Binding { warning != nil } set: { _ in }
        return content
            .sheet(item: shownPassword) { password in
                PasswordView(archive: password.archive, isWrong: password.isWrong, answer: questions.answer)
            }
            .alert("Extract this archive?", isPresented: showsWarning, presenting: warning) { _ in
                Button("Cancel", role: .cancel) { questions.answer(nil) }
                Button("Extract") { questions.answer("") }
            } message: { warning in
                Text(warning.text)
            }
    }

    private var password: Password? {
        guard case .password(let archive, let isWrong) = questions.question else { return nil }
        return Password(archive: archive, isWrong: isWrong)
    }

    private var warning: ArchiveWarning? {
        guard case .warning(let warning) = questions.question else { return nil }
        return warning
    }
}

private struct PasswordView: View {
    @State private var password = ""
    let archive: String
    let isWrong: Bool
    /// Nil when the user gives up.
    let answer: (String?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    PasswordField(title: "Password", text: $password)
                        .submitLabel(.go)
                        .onSubmit(confirm)
                } header: {
                    if isWrong {
                        Label("The password was wrong.", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                            .textCase(nil)
                    }
                } footer: {
                    Text(explanation)
                }
            }
            .navigationTitle("Password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { answer(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Open", action: confirm).disabled(password.isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }

    private var explanation: String {
        isWrong
            ? "If the files in \"\(archive)\" have different passwords, open or extract them one at a time."
            : "\"\(archive)\" is protected. OmniDocs remembers the password only while the archive is open."
    }

    private func confirm() {
        if !password.isEmpty { answer(password) }
    }
}

private extension ArchiveWarning {
    var text: String {
        switch self {
        case .manyFiles(let count):
            "It contains \(count.formatted()) files."
        case .large(let size):
            "Its files need \(size.formatted(.byteCount(style: .file))) of storage."
        case .suspicious(let size, let packed):
            """
            It is only \(packed.formatted(.byteCount(style: .file))) large, but its files need \
            \(size.formatted(.byteCount(style: .file))). Some archives are made this way to fill up the storage. \
            Continue only if you trust the sender.
            """
        }
    }
}
