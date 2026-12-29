import Foundation

/// Text files, whatever encoding they use.
public enum PlainText {
    /// In this order: with equal results the first one wins. 1250 has all Turkmen letters.
    private static let candidates: [String.Encoding] = [
        .windowsCP1252, .windowsCP1250, .windowsCP1254, .windowsCP1251, .russianDOS, .korean,
    ]

    /// Nil for a file that holds no text. The end of the data may be missing.
    public static func decode(_ data: Data) -> String? {
        if data.starts(with: [0xEF, 0xBB, 0xBF]) { return String(decoding: data.dropFirst(3), as: UTF8.self) }
        if data.starts(with: [0xFF, 0xFE]) { return utf16(data.dropFirst(2), isLittleEndian: true) }
        if data.starts(with: [0xFE, 0xFF]) { return utf16(data.dropFirst(2), isLittleEndian: false) }
        if data.contains(0) { return utf16WithoutMark(data) }
        return utf8(data) ?? legacy(data)
    }

    // MARK: Unicode

    /// One damaged character in twenty is still the right encoding. In any other one nearly all are damaged.
    private static func utf8(_ data: Data) -> String? {
        let text = String(decoding: data, as: UTF8.self)
        var foreign = 0, damaged = 0
        for scalar in text.unicodeScalars where !scalar.isASCII {
            foreign += 1
            if scalar == "\u{FFFD}" { damaged += 1 }
        }
        return damaged * 20 <= foreign ? text : nil
    }

    private static func utf16(_ data: Data, isLittleEndian: Bool) -> String {
        let bytes = [UInt8](data)
        let units = stride(from: 0, to: bytes.count - 1, by: 2).map { index in
            let first = UInt16(bytes[index]), second = UInt16(bytes[index + 1])
            return isLittleEndian ? second << 8 | first : first << 8 | second
        }
        return String(decoding: units, as: UTF16.self)
    }

    /// Spaces and line breaks have a zero byte in UTF-16, always on the same side. Anything else with zero
    /// bytes is not a text.
    private static func utf16WithoutMark(_ data: Data) -> String? {
        let sample = data.prefix(4_096)
        var even = 0, odd = 0
        for (index, byte) in sample.enumerated() where byte == 0 {
            if index.isMultiple(of: 2) { even += 1 } else { odd += 1 }
        }
        guard max(even, odd) * 50 >= sample.count, max(even, odd) >= 10 * min(even, odd) else { return nil }
        return utf16(data, isLittleEndian: odd > even)
    }

    // MARK: Encodings from before Unicode

    private static func legacy(_ data: Data) -> String {
        // No character in these encodings contains the byte of a line break.
        let lines = data.split { $0 == 0x0A || $0 == 0x0D }
        let samples = lines.lazy.filter { $0.contains { $0 >= 0x80 } }.prefix(300).map(sample)
        let encoding = EncodingGuess.best(of: candidates, for: Array(samples), tolerance: 0.05) ?? .windowsCP1252
        if let text = String(data: data, encoding: encoding) { return text }
        return lines.map { line in
            String(data: line, encoding: encoding) ?? String(decoding: line.filter { $0 < 0x80 }, as: UTF8.self)
        }.joined(separator: "\n")
    }

    /// The beginning of a very long line, without cutting a Korean character in two.
    private static func sample(_ line: Data) -> [UInt8] {
        let start = line.prefix(2_000)
        guard start.count < line.count, let space = start.lastIndex(of: 0x20) else { return [UInt8](line) }
        return [UInt8](start[..<space])
    }
}
