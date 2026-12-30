import SwiftUI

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
