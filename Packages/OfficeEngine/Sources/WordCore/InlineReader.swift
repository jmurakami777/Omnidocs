import OOXMLCore

/// Reads what stands inside one paragraph.
struct InlineReader {
    private(set) var inlines: [WordInline] = []
    private(set) var anchors: [WordSources.Anchor] = []
    private(set) var comments = WordSources.Comments()
    private var offset = 0
    let context: WordContext
    var sources: WordSources
    /// The comments that began further up and still go on.
    var open: [Int]
    /// The number of footnotes and endnotes so far.
    var notes: Int

    init(context: WordContext, sources: WordSources, open: [Int], notes: Int) {
        self.context = context
        self.sources = sources
        self.open = open
        self.notes = notes
    }

    mutating func read(_ paragraph: XMLElement) {
        comments.all = open
        read(paragraph.elements.flatMap(Self.split), link: nil)
        inlines = WordInline.joined(inlines)
    }

    /// One run for each thing inside, so that things between them can be taken out.
    static func split(_ element: XMLElement) -> [XMLElement] {
        guard element.name == "w:r" else { return [element] }
        let properties = element.first("w:rPr")
        return element.elements.filter { $0.name != "w:rPr" }.map { child in
            XMLElement("w:r", element.attributes, ([properties].compactMap(\.self) + [child]).map(XMLNode.element))
        }
    }

    private mutating func read(_ elements: [XMLElement], link: WordLink?) {
        let fields = FieldScanner.fields(in: elements)
        var index = 0
        while index < elements.count {
            guard let field = fields[index] else {
                read(elements[index], link: link)
                index += 1
                continue
            }
            if let address = field.address {
                read(Array(elements[field.result]), link: WordLink(address))
            } else {
                let kept = Array(elements[index...field.end])
                let style = style(of: kept.last { $0.first("w:t") != nil } ?? kept[0], link: link)
                keep(kept, WordKept.Kind(ofField: field.code), field.label(in: elements), style)
            }
            index = field.end + 1
        }
    }

    private mutating func read(_ element: XMLElement, link: WordLink?) {
        switch element.name {
        case "w:pPr", "w:proofErr": break
        case "w:r": readRun(element, link: link)
        case "w:hyperlink":
            let address = context.address(of: element)
            read(
                element.elements.flatMap(Self.split),
                link: address.map { WordLink($0, source: sources.add(link: element)) }
            )
        case "w:commentRangeStart":
            guard let id = element["w:id"].flatMap(Int.init), context.comments.contains(id) else { break }
            open.append(id)
            if !comments.all.contains(id) { comments.all.append(id) }
            if context.rangedComments.contains(id) { comments.starts.append(id) } else { anchor(element) }
        case "w:commentRangeEnd":
            guard let id = element["w:id"].flatMap(Int.init), open.contains(id) else { break }
            open.removeAll { $0 == id }
            if context.rangedComments.contains(id) { comments.ends.append(id) } else { anchor(element) }
        case "w:ins", "w:moveTo": keep([element], .inserted, element.visibleText, style(of: nil, link: link))
        case "w:del", "w:moveFrom": keep([element], .deleted, element.visibleText, style(of: nil, link: link))
        case "m:oMath", "m:oMathPara": keep([element], .equation, element.visibleText, style(of: nil, link: link))
        case "w:sdt": keep([element], .init(ofControl: element), element.visibleText, style(of: nil, link: link))
        case "w:fldSimple":
            keep([element], .init(ofField: element["w:instr"] ?? ""), element.visibleText, style(of: nil, link: link))
        // Bookmarks and similar things: only beginnings and ends.
        case let name where name.hasSuffix("Start") || name.hasSuffix("End"): anchor(element)
        default: keep([element], .other, element.visibleText, style(of: nil, link: link))
        }
    }

    // MARK: Runs

    private mutating func readRun(_ run: XMLElement, link: WordLink?) {
        guard let child = run.elements.last, child.name != "w:rPr" else { return }
        let style = style(of: run, link: link)
        switch child.name {
        case "w:t": add(.text(child.writtenText, style))
        case "w:tab": add(.text("\t", style))
        case "w:noBreakHyphen": add(.text("\u{2011}", style))
        case "w:softHyphen": add(.text("\u{AD}", style))
        case "w:br": add(.pause(child["w:type"].flatMap(WordBreak.init) ?? .line, style))
        case "w:cr": add(.pause(.line, style))
        case "w:lastRenderedPageBreak": break
        case "w:drawing", "w:pict", "w:object", "mc:AlternateContent":
            if let picture = context.picture(in: child, source: sources.inlines.count) {
                _ = sources.add(inline: [run])
                add(.picture(picture, style))
            } else {
                keep([run], .shape, child.visibleText, style)
            }
        case "w:footnoteReference", "w:endnoteReference":
            notes += 1
            keep([run], .note, String(notes), style)
        case "w:sym": keep([run], .symbol, SymbolFonts.letter(child), style)
        case "w:commentReference":
            // The end of a comment. One without a beginning belongs to a place, not to words.
            guard let id = child["w:id"].flatMap(Int.init), !context.rangedComments.contains(id) else { break }
            anchor(run)
        case "w:fldChar", "w:instrText", "w:delText", "w:delInstrText": anchor(run)
        default: keep([run], .other, child.visibleText, style)
        }
    }

    /// The look of the end of a paragraph. Text that somebody writes into an empty one gets it.
    mutating func look(ofEmpty properties: XMLElement?) -> WordTextStyle? {
        guard let look = properties?.first("w:rPr")?.withoutTrackedMarks, !look.children.isEmpty else { return nil }
        var style = style(of: XMLElement("w:r", [:], [look]), link: nil)
        style.comments = []
        return style
    }

    private mutating func style(of run: XMLElement?, link: WordLink?) -> WordTextStyle {
        let properties = run?.first("w:rPr")
        var style = WordTextStyle(properties, fonts: context.fonts)
        style.link = link
        style.comments = open.sorted()
        if let properties, !WordTextStyle.isPlain(properties, fonts: context.fonts) {
            style.look = sources.add(look: properties)
        }
        return style
    }

    private mutating func add(_ inline: WordInline) {
        inlines.append(inline)
        offset += inline.units.count
    }

    private mutating func keep(
        _ elements: [XMLElement], _ kind: WordKept.Kind, _ label: String, _ style: WordTextStyle
    ) {
        add(.kept(WordKept(source: sources.add(inline: elements), kind: kind, label: label), style))
    }

    private mutating func anchor(_ element: XMLElement) {
        anchors.append(WordSources.Anchor(offset: offset, element: element))
    }
}

extension WordKept.Kind {
    /// - Parameter code: such as "PAGE \\* MERGEFORMAT".
    fileprivate init(ofField code: String) {
        self = switch code.split(whereSeparator: \.isWhitespace).first?.uppercased() {
        case "PAGE": .pageNumber
        case "NUMPAGES": .pageCount
        default: .field
        }
    }

    /// Word often puts the number of the page into a content control of its own.
    fileprivate init(ofControl element: XMLElement) {
        let isNumber = !element.visibleText.isEmpty && element.visibleText.allSatisfy(\.isNumber)
        let codes = isNumber ? element.codes : []
        self = codes.count == 1 ? Self(ofField: codes[0]) : .control
        if self == .field { self = .control }
    }
}

extension XMLElement {
    /// The codes of all fields inside.
    fileprivate var codes: [String] {
        switch name {
        case "w:instrText": [text]
        case "w:fldSimple": [self["w:instr"] ?? ""]
        default: elements.flatMap(\.codes)
        }
    }

    /// The end of a paragraph can be marked as inserted or deleted. Text has other elements for that.
    static let trackedMarks = ["w:ins", "w:del", "w:moveFrom", "w:moveTo"]

    var withoutTrackedMarks: XMLElement { Self.trackedMarks.reduce(self) { $0.removing($1) } }

    /// Spaces at both ends only count when the file says so.
    fileprivate var writtenText: String {
        let text = text.replacing(/[\n\r]/, with: " ")
        if self["xml:space"] == "preserve" { return text }
        return String(text.drop { $0 == " " }.reversed().drop { $0 == " " }.reversed())
    }

    /// What people read, on all levels.
    var visibleText: String {
        var text = ""
        for element in elements {
            switch element.name {
            case "w:t", "w:delText", "m:t": text += element.text
            case "w:tab": text += "\t"
            case "w:br", "w:cr": text += " "
            // The same content once more, for older programs. Codes of fields are not for people.
            case "mc:Fallback", "w:instrText", "w:pPr", "w:rPr", "w:sdtPr": break
            default:
                text += element.visibleText
                if element.name == "w:p" { text += " " }
            }
        }
        return text
    }
}

/// Finds fields: a beginning, a code, and what Word has last calculated. Everything in runs of their own.
struct FieldScanner {
    let end: Int
    /// What people read.
    let result: Range<Int>
    let code: String

    /// The outermost complete fields, by their beginning. A field can also reach over several paragraphs. Then it
    /// is not complete here.
    static func fields(in elements: [XMLElement]) -> [Int: FieldScanner] {
        var open: [(start: Int, separator: Int?)] = [], complete: [Int: FieldScanner] = [:]
        for (index, element) in elements.enumerated() {
            switch element.first("w:fldChar")?["w:fldCharType"] {
            case "begin": open.append((index, nil))
            case "separate": if !open.isEmpty { open[open.count - 1].separator = index }
            case "end":
                guard let field = open.popLast() else { break }
                let result = field.separator.map { $0 + 1..<index } ?? index..<index
                let codes = elements[field.start..<(field.separator ?? index)].compactMap { $0.first("w:instrText") }
                // Only the outermost one counts.
                complete = complete.filter { $0.key < field.start }
                complete[field.start] = FieldScanner(end: index, result: result, code: codes.map(\.text).joined())
            default: break
            }
        }
        return complete
    }

    func label(in elements: [XMLElement]) -> String {
        let label = elements[result].map(\.visibleText).joined()
        return label.isEmpty ? String(code.split(separator: " ").first ?? "") : label
    }

    /// Old files write links as a field.
    var address: String? {
        let link = /^\s*HYPERLINK\s+"([^"]+)"\s*(?:\\[ho]\s*(?:"[^"]*"\s*)?)*$/
        guard !result.isEmpty, let match = code.firstMatch(of: link) else { return nil }
        return String(match.1)
    }
}
