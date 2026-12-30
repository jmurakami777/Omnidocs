import Foundation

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
        let sample = Array(open.prefix(500))
        let best = candidates
            .compactMap { encoding in plausibility(of: sample, in: encoding).map { (encoding, $0) } }
            .max { $0.1 < $1.1 }
        return best?.0 ?? .western
    }

    public static func decode(_ name: StoredName, as encoding: NameEncoding?) -> String {
        if let certain = name.certain { return certain }
        if let text = encoding?.decode(name.bytes) { return text }
        // This always gives a name, even if it is not the right one.
        return NameEncoding.western.decode(name.bytes) ?? String(decoding: name.bytes, as: UTF8.self)
    }

    /// The average over all characters that are not plain ASCII. nil when a name does not fit at all.
    private static func plausibility(of names: [[UInt8]], in encoding: NameEncoding) -> Double? {
        var sum = 0.0, count = 0
        for bytes in names {
            guard let text = encoding.decode(bytes) else { return nil }
            let scores = encoding == .korean ? koreanScores(bytes) : scores(text)
            sum += scores.reduce(0, +)
            count += scores.count
        }
        return count == 0 ? nil : sum / Double(count)
    }

    /// Korean is judged by its bytes: the syllables in daily use stand in one block, and the many rare ones
    /// outside of it are what other encodings turn into.
    private static func koreanScores(_ bytes: [UInt8]) -> [Double] {
        var scores: [Double] = []
        var index = 0
        while index < bytes.count {
            guard bytes[index] >= 0x80, index + 1 < bytes.count else {
                index += 1
                continue
            }
            switch (bytes[index], bytes[index + 1]) {
            case (0xB0...0xC8, 0xA1...0xFE): scores.append(1)
            case (0xCA...0xFD, 0xA1...0xFE): scores.append(0.3) // Chinese characters
            default: scores.append(0)
            }
            index += 2
        }
        return scores
    }

    private static let cyrillic: ClosedRange<Unicode.Scalar> = "\u{400}"..."\u{4FF}"
    private static let commonLetters: Set<Unicode.Scalar> = {
        let russian = "оеаинтсрвлкмдпуяыьзбгчйхжё"
        return Set((russian + russian.uppercased() + "äçöüýňşžğıÄÇÖÜÝŇŞŽĞİ").unicodeScalars)
    }()

    /// 1 for a letter that is common in the languages of these encodings, less for others, and -1 for what
    /// nobody writes: "дОГОВОР", Russian and Latin letters in one word, or four accented letters in a row.
    private static func scores(_ text: String) -> [Double] {
        let scalars = Array(text.unicodeScalars)
        var scores: [Double] = []
        var run = 0
        for (index, scalar) in scalars.enumerated() {
            if scalar.isASCII {
                run = 0
                continue
            }
            run += 1
            let previous = index > 0 ? scalars[index - 1] : nil
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            let isRussian = cyrillic.contains(scalar)
            if !scalar.properties.isAlphabetic
                || (scalar.properties.isUppercase && previous?.properties.isLowercase == true)
                || (isRussian && (isLatin(previous) || isLatin(next)))
                || (!isRussian && run > 3) {
                scores.append(-1)
            } else {
                scores.append(commonLetters.contains(scalar) ? 1 : 0.5)
            }
        }
        return scores
    }

    private static func isLatin(_ scalar: Unicode.Scalar?) -> Bool {
        scalar.map { $0.isASCII && $0.properties.isAlphabetic } ?? false
    }
}
