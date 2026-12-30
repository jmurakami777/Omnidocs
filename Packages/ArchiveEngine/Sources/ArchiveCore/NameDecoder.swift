import TextCore

/// Finds the encoding of file names that do not state one.
public enum NameDecoder {
    /// In this order: with equal results the first one wins. Japanese and Chinese are not guessed, because
    /// they fit almost any sequence of bytes. The user can still choose them.
    private static let candidates: [NameEncoding] = [
        .western, .turkmen, .turkish, .russianDOS, .russianWindows, .korean,
    ]

    /// nil when every name is certain, so that there is nothing to choose.
    public static func guess(for names: [StoredName]) -> NameEncoding? {
        let open = names.filter { $0.certain == nil }.map(\.bytes)
        if open.isEmpty { return nil }
        // Many tools write UTF-8 without saying so. Other encodings almost never look like it by chance.
        if open.allSatisfy({ NameEncoding.unicode.decode($0) != nil }) { return .unicode }

        // Looking at some of the names is enough, and an archive can hold very many.
        let best = EncodingGuess.best(of: candidates.map(\.encoding), for: Array(open.prefix(500)))
        return candidates.first { $0.encoding == best } ?? .western
    }

    public static func decode(_ name: StoredName, as encoding: NameEncoding?) -> String {
        if let certain = name.certain { return certain }
        if let text = encoding?.decode(name.bytes) { return text }
        // This always gives a name, even if it is not the right one.
        return NameEncoding.western.decode(name.bytes) ?? String(decoding: name.bytes, as: UTF8.self)
    }
}
