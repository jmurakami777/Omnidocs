import WordCore

/// Decides which text stands on which sheet of paper. All measures are points.
struct WordPrintPlan: Equatable, Sendable {
    struct Area: Equatable, Sendable {
        var x, y, width, height: Double
    }

    /// Text with the same paper from the first to the last sheet.
    struct Part: Equatable, Sendable {
        let section: WordSection
        /// Which pieces of the page belong to it.
        let first, last: Int
    }

    struct Sheet: Equatable, Sendable {
        let part: Int
        /// Inside of the part, from 0.
        let index: Int
        /// As people count.
        let number: Int
        /// The numbers of the header and the footer.
        let margins: [Int]
    }

    let parts: [Part]
    /// Pages with even numbers have a header and a footer of their own.
    let hasEvenPages: Bool

    /// - Parameter pieces: the number of the section of each piece. Nil: the last one.
    init(pieces: [Int?], sections: [WordSection], hasEvenPages: Bool) {
        self.hasEvenPages = hasEvenPages
        parts = pieces.enumerated().reduce(into: []) { parts, piece in
            let number = min(piece.element ?? sections.count - 1, sections.count - 1), section = sections[number]
            if let last = parts.last, section.isContinuous, last.section.hasSamePaper(as: section) {
                // Goes on below, on the same sheet.
                parts[parts.count - 1] = Part(section: last.section, first: last.first, last: piece.offset)
            } else {
                parts.append(Part(section: section, first: piece.offset, last: piece.offset))
            }
        }
    }

    /// Every header and footer that can appear in a part.
    func margins(of part: Part) -> [WordMargin.Kind: Int] {
        part.section.margins.filter { kind, _ in
            switch kind.pages {
            case .all: true
            case .first: part.section.hasFirstPage
            case .even: hasEvenPages
            }
        }
    }

    /// Between the header and the footer. High ones push the text away, as in Word.
    /// - Parameter heights: of all headers and footers, by their numbers.
    func text(of part: Part, heights: [Int: Double]) -> Area {
        let section = part.section, margins = margins(of: part)
        func height(_ place: WordMargin.Place) -> Double {
            margins.filter { $0.key.place == place }.compactMap { heights[$0.value] }.max() ?? 0
        }
        let header = height(.header), footer = height(.footer)
        let top = header > 0 ? max(section.top, section.header + header) : section.top
        let bottom = footer > 0 ? max(section.bottom, section.footer + footer) : section.bottom
        let room = max(72, section.height - top - bottom)
        return Area(x: section.left, y: top, width: section.textWidth, height: room)
    }

    /// - Parameter height: of the header or footer itself.
    func area(of margin: Int, height: Double, in part: Part) -> Area {
        let section = part.section
        let isHeader = part.section.margins.contains { $0.key.place == .header && $0.value == margin }
        let y = isHeader ? section.header : section.height - section.footer - height
        return Area(x: section.left, y: y, width: section.textWidth, height: height)
    }

    /// - Parameter counts: how many sheets each part needs.
    func sheets(_ counts: [Int]) -> [Sheet] {
        var sheets: [Sheet] = [], next = 1
        for (index, part) in parts.enumerated() {
            next = part.section.firstNumber ?? next
            for sheet in 0..<counts[index] {
                let pages: WordMargin.Pages = if sheet == 0, part.section.hasFirstPage { .first } else {
                    hasEvenPages && next.isMultiple(of: 2) ? .even : .all
                }
                let margins = [WordMargin.Place.header, .footer].compactMap {
                    part.section.margins[WordMargin.Kind($0, pages)]
                }
                sheets.append(Sheet(part: index, index: sheet, number: next, margins: margins))
                next += 1
            }
        }
        return sheets
    }
}

extension WordSection {
    fileprivate func hasSamePaper(as other: WordSection) -> Bool { width == other.width && height == other.height }
}
