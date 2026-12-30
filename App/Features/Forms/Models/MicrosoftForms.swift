import Foundation

/// Which web pages belong to Microsoft Forms, and what the window for them may open.
enum MicrosoftForms {
    enum Decision: Equatable, Sendable {
        case show
        /// Another app is responsible, after a question to the user.
        case askToLeave
        case refuse
    }

    static let start = "https://forms.office.com/"

    private static let hosts: Set<String> = [
        "forms.office.com", "forms.microsoft.com", "forms.cloud.microsoft", "forms.office365.us",
        "customervoice.microsoft.com",
    ]
    private static let marks = CharacterSet(charactersIn: "<>()[]{}\"'«»“”„‘’.,;")

    /// Finds the link in what somebody has pasted, which can be a whole message.
    static func link(in text: String) -> URL? {
        text.split(whereSeparator: \.isWhitespace).lazy.compactMap { link(String($0)) }.first
    }

    private static func link(_ word: String) -> URL? {
        let word = word.trimmingCharacters(in: marks)
        guard var parts = URLComponents(string: word.contains("://") ? word : "https://" + word) else { return nil }
        guard ["http", "https"].contains(parts.scheme?.lowercased() ?? "") else { return nil }
        guard parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        parts.scheme = "https"
        guard let link = parts.url, isForm(link) else { return nil }
        return link
    }

    static func isForm(_ link: URL) -> Bool {
        link.scheme?.lowercased() == "https" && hosts.contains(link.host?.lowercased() ?? "")
    }

    /// Schools and companies have sign-in pages of their own, so every encrypted page is allowed.
    /// The window always shows whose page it is.
    /// - Parameter isWhole: the page fills the window, and is not only a part of another one.
    static func decision(for link: URL, isWhole: Bool) -> Decision {
        switch link.scheme?.lowercased() {
        case "https": .show
        case "about": .show
        case "blob", "data": isWhole ? .refuse : .show
        case "mailto", "tel": isWhole ? .askToLeave : .refuse
        default: .refuse
        }
    }
}

/// What the page wants to know from the user.
struct MicrosoftFormsQuestion: Equatable, Sendable {
    let title: String
    let message: String
    /// The button for yes. Nil: there is nothing to decide.
    let yes: String?
}
