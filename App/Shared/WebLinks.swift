import SwiftUI

extension View {
    /// Asks before a web page opens, because a document can lead anywhere.
    func webLinks() -> some View { modifier(WebLinks()) }
}

extension EnvironmentValues {
    /// What happens to a link on a page.
    @Entry var followLink: @MainActor (URL) -> Void = { _ in }
}

private struct WebLinks: ViewModifier {
    private static let schemes: Set<String> = ["http", "https", "mailto", "tel"]

    @Environment(\.openURL) private var openURL
    @State private var link: URL?
    @State private var isAsking = false

    func body(content: Content) -> some View {
        content
            .environment(\.followLink, { link in
                self.link = link
                isAsking = true
            })
            .alert(isKnown ? "Open this link?" : "This link cannot be opened", isPresented: $isAsking) {
                Button("Cancel", role: .cancel) {}
                if let link, isKnown { Button("Open") { openURL(link) } }
            } message: {
                Text(link?.absoluteString ?? "")
            }
    }

    private var isKnown: Bool { Self.schemes.contains(link?.scheme?.lowercased() ?? "") }
}
