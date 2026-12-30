import ArchiveCore
import StorageCore
import SwiftUI

/// Name, strength and password of a new ZIP file.
struct CompressionView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CompressionDraft
    /// Called before the sheet closes.
    private let compress: (CompressionDraft) -> Void

    init(items: [FileItem], compress: @escaping (CompressionDraft) -> Void) {
        _draft = State(initialValue: CompressionDraft(for: items))
        self.compress = compress
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Name") {
                    TextField("Name", text: $draft.name)
                        .accessibilityIdentifier("name")
                }
                Section {
                    Picker("Compression", selection: $draft.level) {
                        ForEach(CompressionLevel.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
                Section {
                    Toggle("Protect with a password", isOn: $draft.isProtected)
                    if draft.isProtected {
                        PasswordField(title: "Password", text: $draft.password, isNew: true)
                        PasswordField(title: "Repeat the password", text: $draft.repetition, isNew: true)
                    }
                } footer: {
                    if draft.isProtected {
                        Text("""
                        The content is encrypted with AES-256. The names, sizes and dates of the files stay readable. \
                        Nobody can recover a forgotten password.
                        """)
                    }
                }
                if let problem = draft.problem {
                    Text(problem).font(.footnote).foregroundStyle(Theme.quiet).listRowBackground(Color.clear)
                }
            }
            .navigationTitle("Compress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Compress") {
                        compress(draft)
                        dismiss()
                    }
                    .disabled(draft.problem != nil)
                }
            }
        }
    }
}

private extension CompressionLevel {
    var title: String {
        switch self {
        case .store: "None"
        case .fast: "Fast"
        case .normal: "Normal"
        case .smallest: "Smallest file"
        }
    }
}

/// The text can be made visible, because iOS does not offer every keyboard for hidden text.
struct PasswordField: View {
    let title: String
    @Binding var text: String
    /// For something that gets a password now.
    var isNew = false
    @State private var isVisible = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Group {
                if isVisible { TextField(title, text: $text) } else { SecureField(title, text: $text) }
            }
            .focused($isFocused)
            // Two password fields look like a new account to iOS. Then it covers them with a password of its own.
            .textContentType(isNew ? .oneTimeCode : .password)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Button(isVisible ? "Hide password" : "Show password", systemImage: isVisible ? "eye.slash" : "eye") {
                isVisible.toggle()
                isFocused = true
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .frame(minWidth: 44, minHeight: 44)
        }
    }
}
