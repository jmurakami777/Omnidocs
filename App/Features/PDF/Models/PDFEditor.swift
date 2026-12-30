import Foundation
import Observation
import PDFCore

/// What the user has done to the pages of one version of a file, and the tool in use.
@MainActor
@Observable
final class PDFEditor {
    /// Something that has to be typed before it can stand on the page.
    enum Question: Equatable, Identifiable {
        case text(PDFPageID, PDFPoint)
        case note(PDFPageID, PDFPoint)
        case change(PDFMark)

        var id: String { "\(self)" }

        var title: String {
            switch self {
            case .text: "Text"
            case .note: "Note"
            case .change(let mark): if case .note = mark.content { "Note" } else { "Text" }
            }
        }
    }

    /// Width and height of a text in this size that is not wider than the last number. Only the screen knows how
    /// large letters are.
    typealias TextMeasure = @Sendable (String, Double, Double) -> PDFSize

    static let stampSize = 20.0, narrowestText = 60.0
    private static let noteSize = 24.0, signatureWidth = 160.0
    /// Smaller than this is a finger that did not hold still.
    private static let smallestShape = 4.0

    /// What was in the file before.
    let contents: PDFContents
    private(set) var history: PDFHistory
    /// Nil while the user only reads.
    var tool: PDFTool? {
        didSet { if tool != oldValue { selection = nil } }
    }
    private(set) var selection: PDFMark?
    var question: Question?
    /// The words of the next stamp.
    var stamp = PDFTool.stamps[0]
    /// The drawing that the signature tool puts on the page.
    var signature: PDFSignature?
    let preferences: PDFPreferences
    /// While the next version is made out of this one.
    var isLocked = false

    @ObservationIgnored let measure: TextMeasure
    /// The selected mark before a finger began to move it, and whether "undo" knows about the movement.
    @ObservationIgnored private var movement: (start: PDFMark, isRecorded: Bool)?
    /// The field in which the user is typing. All letters together are one step for "undo".
    @ObservationIgnored private var typedField: String?

    /// - Parameter covers: areas that the user has marked in an earlier version, but not blacked out yet.
    init(
        contents: PDFContents, covers: [PDFMark] = [], preferences: PDFPreferences, measure: @escaping TextMeasure
    ) {
        self.contents = contents
        self.preferences = preferences
        self.measure = measure
        history = PDFHistory(covers.reduce(PDFChanges(pageCount: contents.pages.count)) { $0.setting($1) })
    }

    var changes: PDFChanges { history.present }

    /// The visible part of a page, and how it is turned. Nothing may stand beside it.
    func page(_ page: PDFPageID) -> PDFContents.Page {
        guard contents.pages.indices.contains(page.value) else {
            return PDFContents.Page(area: PDFArea(x: 0, y: 0, width: 0, height: 0))
        }
        return contents.pages[page.value]
    }

    // MARK: Undo

    func change(_ next: PDFChanges) { record(next, isNewStep: true) }

    private func record(_ next: PDFChanges, isNewStep: Bool) {
        if isLocked { return }
        history = isNewStep ? history.changed(to: next) : history.replacingLast(with: next)
        typedField = nil
        keepSelectionValid()
    }

    func undo() { go(to: history.undone()) }
    func redo() { go(to: history.redone()) }

    private func go(to history: PDFHistory) {
        self.history = history
        typedField = nil
        keepSelectionValid()
    }

    /// After "undo" the selected mark can be another one, or gone.
    private func keepSelectionValid() {
        guard let selection else { return }
        if let mark = changes.marks.first(where: { $0.id == selection.id }) {
            self.selection = mark
        } else if let origin = selection.origin, !changes.removed.contains(origin) {
            self.selection = contents.marks.first { $0.origin == origin }
        } else {
            self.selection = nil
        }
    }

    // MARK: Adding

    /// Marks words. One area for each line.
    func mark(_ lines: [PDFArea], on page: PDFPageID) {
        guard let tool, let first = lines.first else { return }
        let content: PDFMark.Content? = switch tool {
        case .highlight: .highlight(lines)
        case .underline: .underline(lines)
        case .strikeout: .strikeout(lines)
        case .blackOut: .cover(lines)
        default: nil
        }
        if let content { add(content, in: lines.dropFirst().reduce(first) { $0.united(with: $1) }, on: page) }
    }

    /// Adds the shape between two corners.
    func draw(from start: PDFPoint, to end: PDFPoint, on page: PDFPageID) {
        guard let shape = shape(from: start, to: end, on: page) else { return }
        change(changes.setting(shape))
    }

    /// What `draw` would add. The screen shows it while the finger is still moving.
    func shape(from start: PDFPoint, to end: PDFPoint, on page: PDFPageID) -> PDFMark? {
        guard let tool, start.distance(to: end) >= Self.smallestShape else { return nil }
        let area = PDFArea(from: start, to: end)
        switch tool {
        case .rectangle: return new(.rectangle, in: area, on: page)
        case .ellipse: return new(.ellipse, in: area, on: page)
        case .blackOut: return new(.cover([area]), in: area, on: page)
        case .line, .arrow:
            let (content, room) = PDFMark.line(from: start, to: end, hasArrow: tool == .arrow)
            return new(content, in: room, on: page)
        default: return nil
        }
    }

    /// Adds what a pen has drawn.
    func draw(_ strokes: [[PDFPoint]], on page: PDFPageID) {
        let style = preferences.style(of: .pen)
        guard let mark = PDFMark.drawing(strokes, on: page, color: style.color, lineWidth: style.size) else { return }
        change(changes.setting(mark))
    }

    /// Puts something where the user has touched the page.
    func place(at point: PDFPoint, on page: PDFPageID) {
        switch tool {
        case .text: question = .text(page, point)
        case .note: question = .note(page, point)
        case .stamp:
            let words = measure(stamp, Self.stampSize, .infinity)
            add(
                .stamp(stamp), width: words.width + Self.stampSize, height: words.height + Self.stampSize / 2,
                around: point, on: page
            )
            select(changes.marks.last)
        case .signature:
            if let signature { sign(with: signature, at: point, width: Self.signatureWidth, on: page) }
        default: break
        }
    }

    private func sign(with signature: PDFSignature, at point: PDFPoint, width: Double, on page: PDFPageID) {
        let paper = self.page(page)
        let mark = PDFMark.drawing(
            signature.strokes, ratio: signature.ratio, width: width, around: point, on: page, turn: paper.turn,
            color: preferences.style(of: .signature).color
        )
        let inside = mark.with(area: mark.area.moved(inside: paper.area))
        change(changes.setting(inside))
        select(inside)
    }

    private func add(
        _ content: PDFMark.Content, width: Double, height: Double, around point: PDFPoint, on page: PDFPageID
    ) {
        let paper = self.page(page)
        let area = PDFArea(center: point, width: width, height: height, turn: paper.turn)
        add(content, in: area.moved(inside: paper.area), on: page)
    }

    private func add(_ content: PDFMark.Content, in area: PDFArea, on page: PDFPageID) {
        change(changes.setting(new(content, in: area, on: page)))
    }

    private func new(_ content: PDFMark.Content, in area: PDFArea, on page: PDFPageID) -> PDFMark {
        let style = style
        return PDFMark(
            page: page, content: content, area: area, color: style.color, lineWidth: style.size,
            turn: self.page(page).turn
        )
    }

    // MARK: Words

    /// The words that the question starts with.
    func suggestion(for question: Question) -> String {
        if case .change(let mark) = question { mark.text ?? "" } else { "" }
    }

    /// An empty answer removes a text. A note can be empty.
    func answer(_ question: Question, with typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        switch question {
        case .text(let page, let point):
            guard !text.isEmpty else { return }
            let size = preferences.style(of: .text).size, turn = self.page(page).turn
            add(.text(text, size: size), in: area(of: text, size: size, at: point, turn: turn, on: page), on: page)
            select(changes.marks.last)
        case .note(let page, let point):
            add(.note(text), width: Self.noteSize, height: Self.noteSize, around: point, on: page)
        case .change(let mark):
            if case .text(_, let size) = mark.content {
                guard !text.isEmpty else { return delete(mark) }
                change(changes.setting(mark.with(text: text).with(area: area(of: text, size: size, like: mark))))
            } else {
                change(changes.setting(mark.with(text: text)))
            }
        }
    }

    /// After words or size of a text have changed. Its upper left corner stays.
    func area(of text: String, size: Double, like mark: PDFMark) -> PDFArea {
        area(of: text, size: size, at: mark.area.upperLeft(turn: mark.turn), turn: mark.turn, on: mark.page)
    }

    /// As wide as the words need, but not wider than the page.
    private func area(of text: String, size: Double, at corner: PDFPoint, turn: Int, on page: PDFPageID) -> PDFArea {
        let paper = self.page(page).area
        let edge = paper.upperLeft(turn: turn).moved(right: paper.size(turn: turn).width, turn: turn)
        let needed = measure(text, size, max(Self.narrowestText, edge.distance(rightOf: corner, turn: turn)))
        return PDFArea(upperLeft: corner, width: needed.width, height: needed.height, turn: turn).moved(inside: paper)
    }

    // MARK: Selecting

    func select(_ mark: PDFMark?) {
        if mark != nil { tool = .select }
        selection = mark
    }

    /// Moves the selected mark, or drags one of its handles.
    /// - Parameter start: where the finger touched the page first.
    func drag(_ handle: PDFHandle?, from start: PDFPoint, to point: PDFPoint, isFirstStep: Bool) {
        if isFirstStep { movement = selection.map { ($0, false) } }
        guard let (old, isRecorded) = movement, selection?.id == old.id else { return }
        let new: PDFMark
        if let handle {
            new = withRoomForWords(old.dragging(handle, to: point))
        } else {
            guard old.canMove else { return }
            let area = old.area.moved(x: point.x - start.x, y: point.y - start.y)
            new = old.with(area: area.moved(inside: page(old.page).area))
        }
        if new == selection { return }
        record(changes.setting(new), isNewStep: !isRecorded)
        movement = (old, true)
    }

    /// The words flow into the new width, and the height follows.
    private func withRoomForWords(_ mark: PDFMark) -> PDFMark {
        guard case .text(let text, let size) = mark.content else { return mark }
        let width = max(Self.narrowestText, mark.area.size(turn: mark.turn).width)
        return mark.with(area: PDFArea(
            upperLeft: mark.area.upperLeft(turn: mark.turn), width: width, height: measure(text, size, width).height,
            turn: mark.turn
        ))
    }

    func delete(_ mark: PDFMark) { change(changes.deleting(mark)) }

    // MARK: Form

    func value(of field: PDFField) -> PDFFieldValue { contents.form.value(of: field, in: changes) }

    func fill(_ field: PDFField, with value: PDFFieldValue) {
        // Otherwise the next letter would take the place of an older step.
        if value == self.value(of: field) { return }
        let isTyped = if case .text = value { true } else { false }
        record(changes.setting(value, for: field.name), isNewStep: !isTyped || typedField != field.name)
        if isTyped { typedField = field.name }
    }

    /// Puts a drawn signature into the field for it, as large as it fits.
    func sign(_ place: PDFField.Place, with signature: PDFSignature) {
        let page = PDFPageID(place.page), room = place.area.size(turn: self.page(page).turn)
        let width = min(room.width, room.height * signature.ratio) * 0.9
        sign(with: signature, at: place.area.center, width: width, on: page)
    }
}
