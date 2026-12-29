import Foundation
import Observation
import PDFCore

/// What the user has done to a PDF file since it was opened, and the tool in use.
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

    /// What only the screen knows: how large pages and letters are.
    struct Measure {
        /// The visible part of a page. Texts and stamps must not stand beside it.
        let page: @MainActor (PDFPageID) -> PDFArea
        /// Width and height of a text in this size that is not wider than the last number.
        let text: @MainActor (String, Double, Double) -> (width: Double, height: Double)
    }

    static let stampSize = 20.0
    private static let noteSize = 24.0, signatureWidth = 160.0, narrowestText = 60.0
    /// Smaller than this is a finger that did not hold still.
    private static let smallestShape = 4.0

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

    @ObservationIgnored private let measure: Measure

    init(pageCount: Int, preferences: PDFPreferences, measure: Measure) {
        history = PDFHistory(PDFChanges(pageCount: pageCount))
        self.preferences = preferences
        self.measure = measure
    }

    var changes: PDFChanges { history.present }

    func change(_ next: PDFChanges) {
        history = history.changed(to: next)
        keepSelectionValid()
    }

    func undo() {
        history = history.undone()
        keepSelectionValid()
    }

    func redo() {
        history = history.redone()
        keepSelectionValid()
    }

    /// After "undo" the selected mark can be another one, or gone.
    private func keepSelectionValid() {
        guard let selection else { return }
        if let mark = changes.marks.first(where: { $0.id == selection.id }) {
            self.selection = mark
        } else if selection.origin.map(changes.removed.contains) ?? true {
            self.selection = nil
        }
    }

    // MARK: Style

    /// Of the selected mark, or of the next one.
    var style: PDFTool.Style {
        if let selection {
            if case .text(_, let size) = selection.content { return PDFTool.Style(color: selection.color, size: size) }
            return PDFTool.Style(color: selection.color, size: selection.lineWidth)
        }
        return preferences.style(of: tool ?? .select)
    }

    func setColor(_ color: PDFColor) {
        if let selection { return replaceSelection(with: selection.with(color: color)) }
        if let tool { preferences.setStyle(PDFTool.Style(color: color, size: style.size), of: tool) }
    }

    func setSize(_ size: Double) {
        guard let selection else {
            if let tool { preferences.setStyle(PDFTool.Style(color: style.color, size: size), of: tool) }
            return
        }
        if case .text(let text, _) = selection.content {
            let area = area(of: text, size: size, from: selection.area, on: selection.page)
            replaceSelection(with: selection.with(textSize: size).with(area: area))
        } else {
            replaceSelection(with: selection.with(lineWidth: size))
        }
    }

    // MARK: Adding

    /// Highlights words. One area for each line.
    func mark(_ lines: [PDFArea], on page: PDFPageID) {
        guard let tool, let first = lines.first else { return }
        let content: PDFMark.Content? = switch tool {
        case .highlight: .highlight(lines)
        case .underline: .underline(lines)
        case .strikeout: .strikeout(lines)
        default: nil
        }
        if let content { add(content, in: lines.dropFirst().reduce(first) { $0.united(with: $1) }, on: page) }
    }

    /// Adds the shape between two corners.
    func draw(from start: PDFPoint, to end: PDFPoint, on page: PDFPageID) {
        guard let tool, start.distance(to: end) >= Self.smallestShape else { return }
        let area = PDFArea(from: start, to: end)
        switch tool {
        case .rectangle: add(.rectangle, in: area, on: page)
        case .ellipse: add(.ellipse, in: area, on: page)
        case .line, .arrow:
            // A line that is exactly level needs an area, too.
            let room = area.grown(by: 1)
            add(.line(from: room.part(of: start), to: room.part(of: end), hasArrow: tool == .arrow), in: room, on: page)
        default: break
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
            let words = measure.text(stamp, Self.stampSize, .infinity)
            let width = words.width + Self.stampSize, height = words.height + Self.stampSize / 2
            let area = PDFArea(x: point.x - width / 2, y: point.y - height / 2, width: width, height: height)
            add(.stamp(stamp), in: area.moved(inside: measure.page(page)), on: page)
            select(changes.marks.last)
        case .signature:
            guard let signature else { return }
            let mark = PDFMark.drawing(
                signature.strokes, ratio: signature.ratio, width: Self.signatureWidth, around: point, on: page,
                color: style.color
            )
            let inside = mark.with(area: mark.area.moved(inside: measure.page(page)))
            change(changes.setting(inside))
            select(inside)
        default: break
        }
    }

    private func add(_ content: PDFMark.Content, in area: PDFArea, on page: PDFPageID) {
        let style = style
        change(changes.setting(
            PDFMark(page: page, content: content, area: area, color: style.color, lineWidth: style.size)
        ))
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
            let size = preferences.style(of: .text).size
            let start = PDFArea(x: point.x, y: point.y, width: 0, height: 0)
            add(.text(text, size: size), in: area(of: text, size: size, from: start, on: page), on: page)
            select(changes.marks.last)
        case .note(let page, let point):
            let half = Self.noteSize / 2
            let area = PDFArea(x: point.x - half, y: point.y - half, width: Self.noteSize, height: Self.noteSize)
            add(.note(text), in: area.moved(inside: measure.page(page)), on: page)
        case .change(let mark):
            if case .text(_, let size) = mark.content {
                guard !text.isEmpty else { return delete(mark) }
                let area = area(of: text, size: size, from: mark.area, on: mark.page)
                change(changes.setting(mark.with(text: text).with(area: area)))
            } else {
                change(changes.setting(mark.with(text: text)))
            }
        }
    }

    /// As wide as the words need, but not wider than the page. The upper left corner stays.
    private func area(of text: String, size: Double, from old: PDFArea, on page: PDFPageID) -> PDFArea {
        let page = measure.page(page)
        let needed = measure.text(text, size, max(Self.narrowestText, page.right - old.x))
        return PDFArea(x: old.x, y: old.top - needed.height, width: needed.width, height: needed.height)
            .moved(inside: page)
    }

    // MARK: Selecting

    func select(_ mark: PDFMark?) {
        if mark != nil { tool = .select }
        selection = mark
    }

    /// Moves or resizes the selected mark. All steps of one movement count as one for "undo".
    func moveSelection(to area: PDFArea, isFirstStep: Bool) {
        guard let selection, selection.canMove else { return }
        var area = area
        if case .text(let text, let size) = selection.content, area.width != selection.area.width {
            // The words flow into the new width, and the height follows.
            let width = max(Self.narrowestText, area.width)
            area = PDFArea(x: area.x, y: area.top, width: width, height: -measure.text(text, size, width).height)
        }
        let mark = selection.with(area: area.moved(inside: measure.page(selection.page)))
        let next = changes.setting(mark)
        history = isFirstStep ? history.changed(to: next) : history.replacingLast(with: next)
        self.selection = mark
    }

    private func replaceSelection(with mark: PDFMark) {
        change(changes.setting(mark))
        selection = mark
    }

    func duplicateSelection() {
        guard let selection, selection.canMove else { return }
        let copy = selection.duplicate(inside: measure.page(selection.page))
        change(changes.setting(copy))
        self.selection = copy
    }

    func delete(_ mark: PDFMark) { change(changes.deleting(mark)) }

    func deleteSelection() {
        if let selection { delete(selection) }
    }
}
