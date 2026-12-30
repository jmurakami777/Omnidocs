import Foundation
import WordCore

/// The address of a link as the user types it.
struct WordLink: Equatable {
    let address: String

    /// Nil when nobody could open it.
    init?(typed: String) {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        // A place in the same file.
        if typed.hasPrefix("#"), typed.count > 1 {
            address = typed
            return
        }
        guard !typed.isEmpty, !typed.contains(where: \.isWhitespace) else { return nil }
        // "example.com:8080" has no scheme, "https://intranet" needs no dot.
        let hasScheme = typed.firstIndex(of: ":").map { typed[..<$0].allSatisfy(\.isLetter) } ?? false
        let isMail = !hasScheme && typed.contains("@") && !typed.contains("/")
        if !hasScheme, !typed.contains(".") { return nil }
        let full = hasScheme ? typed : (isMail ? "mailto:" : "https://") + typed
        guard let url = URL(string: full), let scheme = url.scheme?.lowercased() else { return nil }
        switch scheme {
        case "http", "https": guard url.host()?.isEmpty == false else { return nil }
        case "mailto", "tel": guard full.count > scheme.count + 1 else { return nil }
        // Such as "javascript". Nobody needs that in a document.
        default: return nil
        }
        // With signs that other apps can read, too.
        address = url.absoluteString
    }
}

extension WordModel {
    /// The name of the header or footer that the page shows.
    var margin: String? {
        guard let word, let margin = word.margins.first(where: { $0.id == story.margin }) else { return nil }
        return word.title(of: margin)
    }

    /// Puts it at the cursor, not larger than the page.
    func insert(_ picture: PictureFile) async {
        guard let section = word?.sections.first, picture.width > 0, picture.height > 0 else { return }
        let scale = min(1, section.textWidth / picture.width, section.textHeight / picture.height)
        let name = pictures.add(WordEdits.Media(picture.data, kind: picture.kind))
        let width = Self.rounded(picture.width * scale), height = Self.rounded(picture.height * scale)
        await run(.picture(name, width: width, height: height))
    }

    /// The size of a picture that takes a part of the width of the text.
    func size(of picture: WordSelection.Picture, part: Double) -> (width: Double, height: Double)? {
        guard let section = word?.sections.first, let width = picture.width, let height = picture.height, width > 0
        else { return nil }
        let new = section.textWidth * part
        return (Self.rounded(new), Self.rounded(new * height / width))
    }

    private static func rounded(_ points: Double) -> Double { max(1, (points * 100).rounded() / 100) }
}
