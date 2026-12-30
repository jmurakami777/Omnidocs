import Foundation
import PDFCore

/// What `cqpdf_describe` says about a file, in the same words. `Description.cpp` explains them.
struct PDFDescription {
    struct File: Decodable {
        let isSigned, hasXFA, needsLooks: Bool?
        let attachments: Int?
    }

    struct Page: Decodable {
        let area: [Double]
        let turn: Int?
        let marks: [Mark]
    }

    struct Mark: Decodable {
        let index: Int
        let kind: String
        let area: [Double]
        let text, subject, look, start, end: String?
        let color, quads, line: [Double]?
        let flags, opacity, width, turn: Double?
        let strokes: [[Double]]?
        let isReply, isSpecial, hasLook: Bool?
    }

    struct Field: Decodable {
        let object: [Int]
        let name: String
        let title, type, value, state, look, format, keys: String?
        let values: [String]?
        let flags, align: Int?
        let limit: Double?
        let options: [[String]]?
        let isCalculated: Bool?
        let places: [Place]
    }

    struct Place: Decodable {
        let object: [Int]
        let page, index: Int
        let area: [Double]
        let state, on, look, symbol, style: String?
        let flags, turn, width: Double?
        let fill, border: [Double]?
        let hasLook: Bool?
    }

    private struct Line: Decodable {
        let file: File?
        let page: Page?
        let field: Field?
    }

    let file: File
    let pages: [Page]
    let fields: [Field]

    init(_ objects: [Data]) throws {
        // A file can contain texts that are no correct UTF-8. Swift puts a sign in the place of such letters.
        let decoder = JSONDecoder()
        let lines = try objects.map { object in
            try decoder.decode(Line.self, from: Data(String(decoding: object, as: UTF8.self).utf8))
        }
        guard let file = lines.compactMap(\.file).first else { throw PDFError.damaged }
        self.file = file
        pages = lines.compactMap(\.page)
        fields = lines.compactMap(\.field)
    }

    var contents: PDFContents {
        PDFContents(
            pages: pages.map { PDFContents.Page(area: PDFArea(corners: $0.area), turn: $0.turn ?? 0) },
            marks: pages.enumerated().flatMap { number, page in page.marks.compactMap { $0.mark(on: number) } },
            form: PDFForm(Dictionary(grouping: fields.enumerated(), by: \.element.name)
                .sorted { ($0.value.first?.offset ?? 0) < ($1.value.first?.offset ?? 0) }
                .compactMap { Self.field($0.value.map(\.element)) }),
            isSigned: file.isSigned ?? false, hasXFA: file.hasXFA ?? false, needsLooks: file.needsLooks ?? false,
            attachmentCount: file.attachments ?? 0
        )
    }
}

extension PDFArea {
    /// The numbers of two opposite corners.
    init(corners: [Double]) {
        guard corners.count == 4 else {
            self.init(x: 0, y: 0, width: 0, height: 0)
            return
        }
        self.init(from: PDFPoint(x: corners[0], y: corners[1]), to: PDFPoint(x: corners[2], y: corners[3]))
    }
}

// MARK: Marks

extension PDFDescription.Mark {
    private enum Flag {
        static let invisible = 1, hidden = 2, notShown = 32, readOnly = 64, locked = 128
        static let untouchable = invisible | hidden | notShown | readOnly | locked
    }

    /// Nil for what nobody sees, and for what the author has locked.
    func mark(on page: Int) -> PDFMark? {
        let flags = Int(exactly: (flags ?? 0).rounded()) ?? 0
        guard isReply != true, flags & Flag.untouchable == 0 else { return nil }
        let text = PDFTextStyle(operators: look ?? "")
        let color = kind == "FreeText" ? text.color : PDFColor(components: self.color ?? [])
        let page = PDFPageID(page), turn = turn.map { Int(exactly: $0.rounded()) ?? 0 } ?? textTurn
        // A line is exactly between its ends. Its area in the file has some room around it.
        let ends = kind == "Line" ? PDFArea(around: Self.points(line ?? [])) : nil
        let area = ends ?? PDFArea(corners: area)
        let isOther = isSpecial == true || turn % 90 != 0
        return PDFMark(
            page: page, content: isOther ? .other(kind) : content(in: area, style: text), area: area,
            color: (color ?? .black).with(opacity: min(max(opacity ?? 1, 0), 1)), lineWidth: max(width ?? 1, 0),
            turn: (turn % 360 + 360) % 360, origin: PDFMark.Origin(page: page, index: index),
            hasLook: hasLook ?? false
        )
    }

    private func content(in area: PDFArea, style: PDFTextStyle) -> PDFMark.Content {
        switch kind {
        case "Highlight": return .highlight(areas(in: area))
        case "Underline": return .underline(areas(in: area))
        case "StrikeOut": return .strikeout(areas(in: area))
        case "Text": return .note(text ?? "")
        case "Square": return .rectangle
        case "Circle": return .ellipse
        // A text with a background or a frame is more than OmniDocs draws.
        case "FreeText" where (color ?? []).isEmpty && (width ?? 0) == 0:
            return .text(text ?? "", size: style.size ?? 12)
        case "Line": return lineContent(in: area) ?? .other(kind)
        case "Ink":
            let strokes = (strokes ?? []).map(Self.points).filter { !$0.isEmpty }
            guard !strokes.isEmpty, area.width > 0 else { return .other(kind) }
            let part = max(width ?? 1, 0) / area.width
            return .drawing(strokes.map { PDFStroke(points: $0.map(area.part), width: part) })
        case "Stamp" where subject == PDFMark.stampSubject: return .stamp(text ?? "")
        default: return .other(kind)
        }
    }

    /// The first two corners of a line of text lie next to each other in the direction in which it is read.
    private var textTurn: Int {
        let corners = Self.points(quads ?? [])
        guard corners.count >= 4 else { return 0 }
        let right = corners[1].x - corners[0].x, up = corners[1].y - corners[0].y
        if abs(right) >= abs(up) { return right < 0 ? 180 : 0 }
        return up < 0 ? 270 : 90
    }

    /// Four corners for every line of the text.
    private func areas(in area: PDFArea) -> [PDFArea] {
        let corners = Self.points(quads ?? [])
        let areas = stride(from: 0, to: corners.count - corners.count % 4, by: 4)
            .compactMap { PDFArea(around: Array(corners[$0..<$0 + 4])) }
        return areas.isEmpty ? [area] : areas
    }

    private func lineContent(in area: PDFArea) -> PDFMark.Content? {
        let ends = Self.points(line ?? []).map(area.part)
        guard ends.count == 2 else { return nil }
        let arrows: Set = ["OpenArrow", "ClosedArrow"]
        switch (start ?? "None", end ?? "None") {
        case ("None", "None"): return .line(from: ends[0], to: ends[1], hasArrow: false)
        case ("None", let end) where arrows.contains(end): return .line(from: ends[0], to: ends[1], hasArrow: true)
        case (let start, "None") where arrows.contains(start): return .line(from: ends[1], to: ends[0], hasArrow: true)
        default: return nil
        }
    }

    private static func points(_ numbers: [Double]) -> [PDFPoint] {
        stride(from: 0, to: numbers.count - 1, by: 2).map { PDFPoint(x: numbers[$0], y: numbers[$0 + 1]) }
    }
}

// MARK: Fields

extension PDFDescription {
    private enum Flag {
        static let readOnly = 1, required = 1 << 1, multiline = 1 << 12, radio = 1 << 15, button = 1 << 16
        static let combo = 1 << 17, editable = 1 << 18, several = 1 << 21, boxes = 1 << 24
    }

    /// Fields with the same name are one field, which the file repeats.
    private static func field(_ parts: [Field]) -> PDFField? {
        guard let first = parts.first else { return nil }
        let flags = first.flags ?? 0, kind = Self.kind(of: parts)
        return PDFField(
            name: first.name, title: first.title ?? "", kind: kind,
            places: parts.flatMap { part in part.places.map { place($0, of: part, isButton: first.type == "Btn") } },
            isRequired: flags & Flag.required != 0, isReadOnly: flags & Flag.readOnly != 0,
            isCalculated: first.isCalculated ?? false, value: value(of: parts, kind: kind),
            objects: parts.map { PDFObjectID($0.object) }
        )
    }

    private static func kind(of parts: [Field]) -> PDFField.Kind {
        guard let field = parts.first else { return .button }
        let flags = field.flags ?? 0, options = field.options ?? []
        switch field.type {
        case "Tx":
            let script = (field.format ?? "") + (field.keys ?? "")
            if let format = PDFFieldScript(script) { return format.kind }
            return .text(isMultiline: flags & Flag.multiline != 0, limit: field.limit.flatMap(Self.limit))
        case "Ch":
            let lines = options.map { PDFField.Option(value: $0.first ?? "", title: $0.last ?? "") }
            let isCombo = flags & Flag.combo != 0
            return .list(
                lines, canType: isCombo && flags & Flag.editable != 0,
                takesSeveral: !isCombo && flags & Flag.several != 0, isListBox: !isCombo
            )
        case "Btn" where flags & Flag.button == 0:
            let states = parts.flatMap(\.places).compactMap(\.on)
                .reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            if flags & Flag.radio == 0, states.count < 2 { return .checkbox(on: states.first ?? "Yes") }
            return .radio(states.map { PDFField.Option(value: $0, title: title(of: $0, options)) })
        case "Sig": return .signature
        default: return .button
        }
    }

    private static func limit(_ number: Double) -> Int? {
        number >= 1 && number < 1_000_000 ? Int(number) : nil
    }

    /// Some forms only number their buttons and keep the names in a list.
    private static func title(of state: String, _ options: [[String]]) -> String {
        if let number = Int(state), options.indices.contains(number), let title = options[number].last { return title }
        return PDFValue.decodedName(state)
    }

    private static func value(of parts: [Field], kind: PDFField.Kind) -> PDFFieldValue {
        let given = parts.first { $0.value != nil || $0.values != nil || $0.state != nil } ?? parts.first
        switch kind {
        case .text, .date, .number, .signature, .button: return .text(given?.value ?? "")
        case .checkbox, .radio:
            let state = given?.state ?? parts.flatMap(\.places).compactMap(\.state).first { $0 != "Off" }
            return .choice(state == "Off" ? nil : state)
        case .list(let options, _, _, _):
            let values = given?.values ?? given?.value.map { [$0] } ?? []
            // Some apps store the words that people read instead of the value.
            return .choices(values.map { value in
                if options.contains(where: { $0.value == value }) { return value }
                return options.first { $0.title == value }?.value ?? value
            })
        }
    }

    private static func place(_ place: Place, of field: Field, isButton: Bool) -> PDFField.Place {
        let hasBoxes = field.type == "Tx" && (field.flags ?? 0) & Flag.boxes != 0
        return PDFField.Place(
            page: place.page, area: PDFArea(corners: place.area), choice: isButton ? place.on ?? "Yes" : nil,
            style: PDFFieldStyle(
                text: PDFTextStyle(operators: place.look ?? field.look ?? ""),
                alignment: PDFFieldStyle.Alignment(rawValue: field.align ?? 0) ?? .left,
                background: PDFColor(components: place.fill ?? []),
                borderColor: PDFColor(components: place.border ?? []), borderWidth: max(place.width ?? 1, 0),
                border: borders[place.style ?? "S"] ?? .solid, symbol: symbols[place.symbol ?? "4"] ?? .check,
                turn: (Int(exactly: (place.turn ?? 0).rounded()) ?? 0) / 90 % 4 * 90,
                boxes: hasBoxes ? field.limit.flatMap(limit) : nil
            ),
            hasLook: place.hasLook ?? false, object: PDFObjectID(place.object)
        )
    }

    private static let borders: [String: PDFFieldStyle.Border] = [
        "S": .solid, "D": .dashed, "B": .raised, "I": .sunken, "U": .underline,
    ]
    /// The letters of the font ZapfDingbats.
    private static let symbols: [String: PDFFieldStyle.Symbol] = [
        "4": .check, "8": .cross, "l": .circle, "u": .diamond, "n": .square, "H": .star,
    ]
}

extension PDFObjectID {
    init(_ numbers: [Int]) {
        self.init(numbers.first ?? 0, numbers.count > 1 ? numbers[1] : 0)
    }
}
