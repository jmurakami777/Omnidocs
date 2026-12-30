import SwiftUI

/// In which languages the text of scanned pages is recognized.
struct PDFRecognitionSheet: View {
    @Environment(\.dismiss) private var dismiss
    /// What iOS offers, such as "ko-KR".
    let languages: [String]
    let preferences: PDFPreferences
    /// Called before the sheet closes.
    let start: ([String]) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    line("Find out by itself", isChosen: chosen.isEmpty) { preferences.languages = [] }
                } footer: {
                    Text(
                        """
                        Pages without text get an invisible layer of words, so that you can search and copy them. \
                        Everything happens on this device.
                        """
                    )
                }
                Section {
                    ForEach(languages, id: \.self) { language in
                        line(Self.name(of: language), isChosen: chosen.contains(language)) { toggle(language) }
                    }
                } header: {
                    Text("Languages")
                } footer: {
                    Text(
                        """
                        iOS does not know Turkmen. With another language in Latin letters most words are right, but \
                        check ä, ň, ö, ş, ü, ý and ž.
                        """
                    )
                }
            }
            .navigationTitle("Recognize text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        start(chosen)
                        dismiss()
                    }
                }
            }
        }
    }

    /// Without those that only an older iOS knew.
    private var chosen: [String] { preferences.languages.filter(languages.contains) }

    private func toggle(_ language: String) {
        preferences.languages = chosen.contains(language) ? chosen.filter { $0 != language } : chosen + [language]
    }

    private func line(_ title: String, isChosen: Bool, _ choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack {
                Text(title).foregroundStyle(Color.primary)
                Spacer()
                if isChosen { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
            }
            .contentShape(.rect)
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private static func name(of language: String) -> String {
        Locale.current.localizedString(forIdentifier: language) ?? language
    }
}
