import Foundation

/// Pages as people write them: "1-3, 5, 8-". Every part becomes a file of its own when a PDF is split.
public enum PDFPageRanges {
    public enum Problem: Error, Equatable, Sendable {
        case empty
        /// The part that nobody can understand.
        case unclear(String)
        case noSuchPage(String)
    }

    /// Pages are counted from 0 in the result. "5-3" means the pages 3 to 5.
    public static func parse(_ text: String, pageCount: Int) throws(Problem) -> [ClosedRange<Int>] {
        let parts = text.split { ",;".contains($0) }.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if parts.isEmpty { throw .empty }
        var ranges: [ClosedRange<Int>] = []
        for part in parts { ranges.append(try range(part, pageCount: pageCount)) }
        return ranges
    }

    /// A new file after every `count` pages.
    public static func every(_ count: Int, pageCount: Int) -> [ClosedRange<Int>] {
        let count = max(1, count)
        return stride(from: 0, to: pageCount, by: count).map { $0...min($0 + count, pageCount) - 1 }
    }

    /// The opposite of `parse`.
    public static func text(_ pages: [Int]) -> String {
        var ranges: [ClosedRange<Int>] = []
        for page in pages {
            if let last = ranges.last, last.upperBound + 1 == page {
                ranges[ranges.count - 1] = last.lowerBound...page
            } else {
                ranges.append(page...page)
            }
        }
        return ranges.map { $0.count == 1 ? "\($0.lowerBound + 1)" : "\($0.lowerBound + 1)-\($0.upperBound + 1)" }
            .joined(separator: ", ")
    }

    private static func range(_ part: String, pageCount: Int) throws(Problem) -> ClosedRange<Int> {
        // People type different dashes, and phones put them in by themselves.
        let dashes = "-\u{2013}\u{2014}\u{2212}"
        let ends = part.split(maxSplits: 1, omittingEmptySubsequences: false) { dashes.contains($0) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = ends.first, let last = ends.last, !(first.isEmpty && last.isEmpty) else {
            throw .unclear(part)
        }
        guard let start = first.isEmpty ? 1 : Int(first), let end = last.isEmpty ? pageCount : Int(last) else {
            throw .unclear(part)
        }
        guard min(start, end) >= 1, max(start, end) <= pageCount else { throw .noSuchPage(part) }
        return min(start, end) - 1...max(start, end) - 1
    }
}

extension PDFPageRanges.Problem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .empty: "Enter pages such as 1-3, 5, 8-."
        case .unclear(let part): "\"\(part)\" is not clear. Enter pages such as 1-3, 5, 8-."
        case .noSuchPage(let part): "The file has no page \"\(part)\"."
        }
    }
}
