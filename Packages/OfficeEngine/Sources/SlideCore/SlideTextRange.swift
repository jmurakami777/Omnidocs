import OOXMLCore

/// The text as one line of letters, as a text field wants it. Places count UTF-16 units.
extension SlideTextEdit {
    /// A new line in the same paragraph.
    public static let lineBreak = "\u{2028}"

    /// Letters with the same look. Between two paragraphs stands a piece with "\n".
    public struct Piece: Hashable, Sendable {
        public var text: String
        public var properties: XMLElement?
        /// Only for numbers and dates.
        public var field: XMLElement?
        public var paragraph: XMLElement?

        public init(text: String, properties: XMLElement?, field: XMLElement? = nil, paragraph: XMLElement?) {
            (self.text, self.properties, self.field, self.paragraph) = (text, properties, field, paragraph)
        }
    }

    public var flat: String {
        paragraphs.map { $0.runs.map { $0.kind == .line ? Self.lineBreak : $0.text }.joined() }.joined(separator: "\n")
    }

    /// - Parameters:
    ///   - paragraph: for the last paragraph, when it is empty.
    ///   - end: how letters would look at the end.
    public init(pieces: [Piece], paragraph: XMLElement?, end: XMLElement?) {
        var paragraphs: [Paragraph] = [], current = Paragraph(runs: [], properties: nil), isNew = true
        for piece in pieces {
            for part in Self.parts(of: piece.text) {
                if isNew { (current, isNew) = (Paragraph(runs: [], properties: piece.paragraph), false) }
                if part == "\n" {
                    current.end = Self.end(piece.properties)
                    paragraphs.append(current)
                    isNew = true
                } else {
                    current.runs.append(Self.run(part, piece))
                }
            }
        }
        if isNew { current = Paragraph(runs: [], properties: paragraph) }
        current.end = Self.end(end)
        self.init(paragraphs: paragraphs + [current])
    }

    private static func run(_ text: String, _ piece: Piece) -> Run {
        // Somebody who goes on after the end of a paragraph takes over its look, but not its name.
        var properties = piece.properties
        properties?.name = "a:rPr"
        if text == lineBreak { return Run(text: "\n", properties: properties, kind: .line) }
        // Somebody who writes into a number wants to have a text.
        if let field = piece.field, field.first("a:t")?.text == text {
            return Run(text: text, properties: properties, kind: .field(field))
        }
        return Run(text: text, properties: properties)
    }

    /// Breaks stand alone.
    private static func parts(of text: String) -> [String] {
        var parts: [String] = [], current = ""
        for letter in text.unicodeScalars {
            if letter == "\n" || letter == "\u{2028}" {
                if !current.isEmpty { parts.append(current) }
                parts.append(String(letter))
                current = ""
            } else {
                current.unicodeScalars.append(letter)
            }
        }
        return current.isEmpty ? parts : parts + [current]
    }

    private static func end(_ properties: XMLElement?) -> XMLElement? {
        guard var end = properties else { return nil }
        end.name = "a:endParaRPr"
        return end
    }

    /// Neighbours with the same look are one piece. Then two texts can be compared.
    public var joined: SlideTextEdit {
        SlideTextEdit(paragraphs: paragraphs.map { paragraph in
            var copy = paragraph
            copy.runs = paragraph.runs.reduce(into: []) { runs, run in
                if run.kind == .text, run.text.isEmpty { return }
                if run.kind == .text, let last = runs.last, last.kind == .text, last.properties == run.properties {
                    runs[runs.count - 1].text += run.text
                } else {
                    runs.append(run)
                }
            }
            return copy
        })
    }

    // MARK: Changing a part

    private func length(of run: Run) -> Int { run.kind == .line ? 1 : run.text.utf16.count }

    /// Letters in the range get another look.
    public func changing(_ range: Range<Int>, _ change: SlideRunChange) -> SlideTextEdit {
        var place = 0
        var copy = self
        for index in paragraphs.indices {
            var runs: [Run] = []
            for run in paragraphs[index].runs {
                let start = place, end = place + length(of: run)
                place = end
                let from = max(range.lowerBound, start) - start, to = min(range.upperBound, end) - start
                guard from < to else {
                    runs.append(run)
                    continue
                }
                runs += pieces(of: run, from, to, change)
            }
            copy.paragraphs[index].runs = runs
            // The end of a paragraph that is chosen as a whole.
            if range.contains(place) {
                copy.paragraphs[index].end = change.applied(to: paragraphs[index].end, name: "a:endParaRPr")
            }
            place += 1
        }
        return copy
    }

    private func pieces(of run: Run, _ from: Int, _ to: Int, _ change: SlideRunChange) -> [Run] {
        var changed = run
        changed.properties = change.applied(to: run.properties)
        guard run.kind == .text else { return [changed] }
        let units = Array(run.text.utf16)
        func part(_ range: Range<Int>, _ properties: XMLElement?) -> [Run] {
            range.isEmpty ? [] : [Run(text: String(decoding: units[range], as: UTF16.self), properties: properties)]
        }
        return part(0..<from, run.properties) + part(from..<to, changed.properties)
            + part(to..<units.count, run.properties)
    }

    /// Paragraphs that the range touches. An empty range stands for the place where somebody writes.
    public func changing(_ range: Range<Int>, _ change: SlideParagraphChange) -> SlideTextEdit {
        var place = 0
        var copy = self
        for index in paragraphs.indices {
            let end = place + paragraphs[index].runs.reduce(0) { $0 + length(of: $1) }
            let isTouched = range.lowerBound <= end && (range.upperBound > place || range.lowerBound >= place)
            if isTouched { copy.paragraphs[index].properties = change.applied(to: paragraphs[index].properties) }
            place = end + 1
        }
        return copy
    }
}

extension SlideText {
    /// How the letter in front of this place looks, and its paragraph. Places count as in `SlideTextEdit`.
    public func look(at place: Int) -> (run: SlideRunLook, paragraph: SlideParagraph)? {
        var start = 0
        for paragraph in paragraphs {
            var end = start, found: SlideRunLook?
            for run in paragraph.runs {
                end += run.kind == .line ? 1 : run.text.utf16.count
                if found == nil, place <= end { found = run.look }
            }
            if place <= end { return (found ?? paragraph.runs.last?.look ?? paragraph.endLook, paragraph) }
            start = end + 1
        }
        return paragraphs.last.map { ($0.runs.last?.look ?? $0.endLook, $0) }
    }
}

extension Deck {
    /// How a text fits into its shape, after somebody has changed it.
    /// - Parameter scale: how much smaller the letters are. 1 is their own size.
    public mutating func setFit(scale: Double, of item: Int, on slide: Int) {
        changeShape(item, on: slide) { shape in
            guard shape.first("p:txBody") != nil else { return shape }
            return shape.changing("p:txBody") { body in
                body.changing("a:bodyPr") { frame in
                    var fit = XMLElement("a:normAutofit")
                    if scale < 1 { fit["fontScale"] = Percent.write(scale) }
                    // Closer lines are part of the same way to save room.
                    if scale < 0.9 { fit["lnSpcReduction"] = Percent.write(scale < 0.7 ? 0.2 : 0.1) }
                    let order = [
                        "a:prstTxWarp", "a:normAutofit", "a:scene3d", "a:sp3d", "a:flatTx", "a:extLst",
                    ]
                    return frame.removing("a:noAutofit").removing("a:spAutoFit").setting(fit, order: order)
                }
            }
        }
    }
}
