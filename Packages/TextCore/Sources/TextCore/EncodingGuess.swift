import Foundation

/// Finds the encoding of text that does not state one.
public enum EncodingGuess {
    /// The candidate that turns the bytes into what people write. With equal results the first one wins.
    /// Nil when none fits. Japanese and Chinese should not be candidates: they fit almost any bytes.
    /// - Parameter tolerance: the share of samples that may be damaged.
    public static func best(
        of candidates: [String.Encoding], for samples: [[UInt8]], tolerance: Double = 0
    ) -> String.Encoding? {
        candidates
            .compactMap { encoding in plausibility(of: samples, in: encoding, tolerance).map { (encoding, $0) } }
            .max { $0.1 < $1.1 }?.0
    }

    /// The average over all characters that are not plain ASCII. Nil when too many samples do not fit at all.
    private static func plausibility(
        of samples: [[UInt8]], in encoding: String.Encoding, _ tolerance: Double
    ) -> Double? {
        var sum = 0.0, count = 0, failures = 0
        for bytes in samples {
            guard let text = String(data: Data(bytes), encoding: encoding) else {
                failures += 1
                if Double(failures) > tolerance * Double(samples.count) { return nil }
                continue
            }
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

/// Code pages of Windows and DOS that Foundation knows only by number. The numbers never change.
extension String.Encoding {
    public static let westernDOS = String.Encoding(rawValue: 0x8000_0400) // 437
    public static let centralEuropeanDOS = String.Encoding(rawValue: 0x8000_0412) // 852, has all Turkmen letters
    public static let turkishDOS = String.Encoding(rawValue: 0x8000_0414) // 857
    public static let russianDOS = String.Encoding(rawValue: 0x8000_041B) // 866
    public static let japaneseWindows = String.Encoding(rawValue: 0x8000_0420) // 932
    public static let chineseWindows = String.Encoding(rawValue: 0x8000_0421) // 936
    public static let korean = String.Encoding(rawValue: 0x8000_0422) // 949
}
