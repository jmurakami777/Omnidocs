import PDFCore

/// How the pages of a file are going to be spread over new files.
struct PDFSplitDraft: Equatable, Sendable {
    enum Way: CaseIterable, Identifiable, Sendable {
        case parts, equally

        var id: Self { self }

        var title: String {
            switch self {
            case .parts: "By page numbers"
            case .equally: "Into equal parts"
            }
        }
    }

    /// More files than anybody wants to look through.
    static let mostFiles = 200

    let pageCount: Int
    var way = Way.parts
    /// Such as "1-3, 5, 8-". Every part becomes a file.
    var typed = ""
    /// How many pages each file gets.
    var size = 1

    init(pageCount: Int) {
        self.pageCount = pageCount
    }

    /// The pages of each new file, counted from 0. Empty as long as something has to be corrected.
    var parts: [ClosedRange<Int>] {
        switch way {
        case .parts: (try? PDFPageRanges.parse(typed, pageCount: pageCount)) ?? []
        case .equally: PDFPageRanges.every(size, pageCount: pageCount)
        }
    }

    /// What has to be corrected first.
    var problem: String? {
        if way == .parts {
            do {
                _ = try PDFPageRanges.parse(typed, pageCount: pageCount)
            } catch {
                return error.localizedDescription
            }
        }
        return parts.count > Self.mostFiles ? "These are more than \(Self.mostFiles) files." : nil
    }

    /// What is going to happen, in words.
    var summary: String {
        let pages = parts.map { PDFPageRanges.text(Array($0)) }, count = pages.count
        let list = pages.prefix(6).joined(separator: ", ") + (count > 6 ? " and so on" : "")
        return "\(count) new file\(count == 1 ? "" : "s") with the pages \(list). This file stays as it is."
    }
}
