import SwiftUI

/// The text can be made visible, because iOS does not offer every keyboard for hidden text.
struct PasswordField: View {
    let title: String
    @Binding var text: String
    @State private var isVisible = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack {
            Group {
                if isVisible { TextField(title, text: $text) } else { SecureField(title, text: $text) }
            }
            .focused($isFocused)
            // Otherwise iOS takes two such fields for a new account and offers a password of its own.
            .textContentType(.password)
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
