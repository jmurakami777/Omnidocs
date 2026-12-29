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

    private static let commonLetters = Set("оеаинтсрвлкмдпуяыьзбгчйхж".unicodeScalars)
        .union("äçöüýňşžğıÄÇÖÜÝŇŞŽĞİ".unicodeScalars)

    private static func scores(_ text: String) -> [Double] {
        var scores: [Double] = []
        var previous: Unicode.Scalar?
        for scalar in text.unicodeScalars {
            defer { previous = scalar }
            if scalar.isASCII { continue }
            let isLetter = scalar.properties.isAlphabetic
            if isLetter, scalar.properties.isUppercase, previous?.properties.isLowercase == true {
                scores.append(-1) // "дОГОВОР" is not how people write.
            } else if commonLetters.contains(scalar) {
                scores.append(1)
            } else {
                scores.append(isLetter ? 0.5 : -1)
            }
        }
        return scores
    }
}
