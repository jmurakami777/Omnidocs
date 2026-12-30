import PDFCore
import SwiftUI

/// Passwords for a PDF, and what other people may do with it.
struct PDFProtectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = PDFPasswordDraft()
    let isProtected: Bool
    /// Nil takes the protection off. Called before the sheet closes.
    let protect: (PDFPasswords?) -> Void

    var body: some View {
        NavigationStack {
            Form {
                if isProtected {
                    Section {
                        Button("Remove the password", systemImage: "lock.open", role: .destructive) { finish(nil) }
                    } footer: {
                        Text("Then everybody can open and change the file.")
                    }
                }
                Section {
                    PasswordField(title: "Password", text: $draft.opening, isNew: true)
                    PasswordField(title: "Repeat the password", text: $draft.openingAgain, isNew: true)
                } header: {
                    Text("For opening the file")
                } footer: {
                    Text("The file is encrypted with AES-256. Nobody can recover a forgotten password.")
                }
                limits
                if let problem = draft.problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.quiet).listRowBackground(Color.clear)
                } else if let warning = draft.warning {
                    Text(warning).font(.footnote).listRowBackground(Color.clear)
                }
            }
            .navigationTitle(isProtected ? "Change the protection" : "Protect")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Protect") {
                        if let passwords = try? draft.passwords() { finish(passwords) }
                    }
                    .disabled(draft.problem != nil)
                }
            }
        }
    }

    private var limits: some View {
        Section {
            Toggle("Limit what others may do", isOn: $draft.isLimited)
            if draft.isLimited {
                PasswordField(title: "Password for changes", text: $draft.changing, isNew: true)
                PasswordField(title: "Repeat the password for changes", text: $draft.changingAgain, isNew: true)
                ForEach(PDFPasswordDraft.rights) { right in
                    Toggle(right.title, isOn: Binding {
                        draft.isAllowed(right)
                    } set: { _ in
                        draft.toggle(right)
                    })
                }
            }
        } footer: {
            if draft.isLimited {
                Text(
                    """
                    Without the password for changes, people may do only what is switched on. Some apps ignore such \
                    limits. Only the password for opening really keeps the content secret.
                    """
                )
            }
        }
    }

    private func finish(_ passwords: PDFPasswords?) {
        protect(passwords)
        dismiss()
    }
}
