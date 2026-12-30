import OOXMLCore

/// Changing texts and looks.
extension Deck {
    /// Where a text is.
    public enum TextPlace: Hashable, Sendable {
        case shape(Int)
        case cell(Int, row: Int, column: Int)

        public var item: Int {
            switch self {
            case .shape(let item), .cell(let item, _, _): item
            }
        }
    }

    public func text(at place: TextPlace, on slide: Int) -> SlideTextEdit? {
        guard let index = index(of: slide), let tree = slides[index].xml.at("p:cSld", "p:spTree"),
            let shape = ShapeTree.shape(place.item, in: tree) else { return nil }
        switch place {
        case .shape:
            guard shape.name == "p:sp" else { return nil }
            return shape.first("p:txBody").map(SlideTextEdit.init) ?? SlideTextEdit(paragraphs: [])
        case .cell(_, let row, let column):
            let rows = shape.at("a:graphic", "a:graphicData", "a:tbl")?.all("a:tr") ?? []
            guard rows.indices.contains(row) else { return nil }
            let cells = rows[row].all("a:tc")
            guard cells.indices.contains(column) else { return nil }
            return cells[column].first("a:txBody").map(SlideTextEdit.init) ?? SlideTextEdit(paragraphs: [])
        }
    }

    public mutating func setText(_ text: SlideTextEdit, at place: TextPlace, on slide: Int) {
        guard let old = self.text(at: place, on: slide), old.joined != text.joined else { return }
        changeShape(place.item, on: slide) { shape in
            switch place {
            case .shape:
                guard shape.name == "p:sp" else { return shape }
                return shape.setting(text.written(to: shape.first("p:txBody") ?? SlideParts.body([])))
            case .cell(_, let row, let column): return Self.changed(shape, row, column, text)
            }
        }
        if text.paragraphs.count < old.paragraphs.count, let index = index(of: slide) {
            slides[index].xml = SlideTiming.without(
                paragraphsFrom: max(text.paragraphs.count, 1), of: place.item, slides[index].xml
            )
        }
    }

    private static func changed(_ frame: XMLElement, _ row: Int, _ column: Int, _ text: SlideTextEdit) -> XMLElement {
        frame.changing("a:graphic") { graphic in
            graphic.changing("a:graphicData") { data in
                data.changing("a:tbl") { table in
                    changed(table, "a:tr", row) { line in
                        changed(line, "a:tc", column) { cell in
                            let empty = XMLElement("a:txBody", [:], [XMLElement("a:bodyPr"), XMLElement("a:lstStyle")])
                            let body = text.written(to: cell.first("a:txBody") ?? empty)
                            return cell.setting(body, order: ["a:txBody", "a:tcPr", "a:extLst"])
                        }
                    }
                }
            }
        }
    }

    /// Changes one of several children with the same name.
    private static func changed(
        _ xml: XMLElement, _ name: String, _ number: Int, _ change: (XMLElement) -> XMLElement
    ) -> XMLElement {
        var copy = xml, count = 0
        for index in copy.children.indices {
            guard case .element(let child) = copy.children[index], child.name == name else { continue }
            if count == number { copy.children[index] = .element(change(child)) }
            count += 1
        }
        return copy
    }

    /// How a text looks that is not in the file yet. It has the same paragraphs and runs.
    public func shown(_ text: SlideTextEdit, at place: TextPlace, on slide: Int) -> SlideText? {
        var copy = self
        copy.setText(text, at: place, on: slide)
        return copy.shownText(at: place, on: slide)
    }

    public func shownText(at place: TextPlace, on slide: Int) -> SlideText? {
        let item = scene(of: slide)?.item(place.item)
        guard case .cell(_, let row, let column) = place else { return item?.text }
        guard case .table(let table)? = item?.content, table.cells.indices.contains(row),
            table.cells[row].indices.contains(column) else { return nil }
        return table.cells[row][column].text
    }

    /// Changes all letters or paragraphs of a text.
    public mutating func change(
        _ place: TextPlace, on slide: Int, runs: SlideRunChange? = nil, paragraphs: SlideParagraphChange? = nil
    ) {
        guard var text = text(at: place, on: slide) else { return }
        if text.paragraphs.isEmpty { text.paragraphs = [.init(runs: [], properties: nil)] }
        for index in text.paragraphs.indices {
            var paragraph = text.paragraphs[index]
            if let paragraphs { paragraph.properties = paragraphs.applied(to: paragraph.properties) }
            if let runs {
                paragraph.runs = paragraph.runs.map { run in
                    var run = run
                    run.properties = runs.applied(to: run.properties)
                    return run
                }
                paragraph.end = runs.applied(to: paragraph.end, name: "a:endParaRPr")
            }
            text.paragraphs[index] = paragraph
        }
        setText(text, at: place, on: slide)
    }

    public mutating func setAnchor(_ anchor: SlideText.Anchor, of item: Int, on slide: Int) {
        changeShape(item, on: slide) { shape in
            guard shape.first("p:txBody") != nil else { return shape }
            return shape.changing("p:txBody") { body in
                body.changing("a:bodyPr") { frame in
                    var frame = frame
                    frame["anchor"] = anchor.rawValue
                    return frame
                }
            }
        }
    }

    // MARK: Fill and line

    public mutating func setFill(_ paint: SlidePaint, of item: Int, on slide: Int) {
        changeLook(item, on: slide) { paint.fill($0, order: FrameWriter.lookOrder) }
    }

    /// - Parameter width: nil leaves it as it is.
    public mutating func setLine(_ paint: SlidePaint?, width: Double?, of item: Int, on slide: Int) {
        let order = SlidePaint.fills + [
            "a:prstDash", "a:custDash", "a:round", "a:bevel", "a:miter", "a:headEnd", "a:tailEnd", "a:extLst",
        ]
        changeLook(item, on: slide) { look in
            look.changing("a:ln", order: FrameWriter.lookOrder) { line in
                var line = paint.map { $0.fill(line, order: order) } ?? line
                if let width { line["w"] = Length.write(min(max(width, 0), 1_584)) }
                return line
            }
        }
    }

    private mutating func changeLook(_ item: Int, on slide: Int, _ change: (XMLElement) -> XMLElement) {
        changeShape(item, on: slide) { shape in
            ["p:sp", "p:cxnSp", "p:pic"].contains(shape.name) ? shape.changing("p:spPr", change) : shape
        }
    }

    public mutating func setExplanation(_ text: String, of item: Int, on slide: Int) {
        changeShape(item, on: slide) { shape in
            var copy = shape
            for index in copy.children.indices {
                guard case .element(let names) = copy.children[index], names.name.hasPrefix("p:nv") else { continue }
                copy.children[index] = .element(names.changing("p:cNvPr") { details in
                    var details = details
                    details["descr"] = text.isEmpty ? nil : text
                    return details
                })
            }
            return copy
        }
    }
}
