import SwiftUI

/// Asks for the password of a file. It closes only through its buttons.
struct PasswordSheet: View {
    @State private var password = ""
    let explanation: String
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
                    if isWrong { WrongPasswordLabel() }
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

    private func confirm() {
        if !password.isEmpty { answer(password) }
    }
}

struct WrongPasswordLabel: View {
    var body: some View {
        Label("The password was wrong.", systemImage: "exclamationmark.triangle.fill")
            .foregroundStyle(.red)
            .textCase(nil)
    }
}
