import PDFCore
import PDFEngine
import PDFKit
import UIKit

/// What the tools do when somebody touches the page. The screen asks the editor what is there, and tells it what to
/// change.
extension PDFPageOverlay: UIGestureRecognizerDelegate {
    func followTouches() {
        tap.addTarget(self, action: #selector(tapped))
        drag.addTarget(self, action: #selector(dragged))
        drag.maximumNumberOfTouches = 1
        drag.delegate = self
        addGestureRecognizer(tap)
        addGestureRecognizer(drag)
    }

    private func point(of recognizer: UIGestureRecognizer) -> PDFPoint? { point(at: recognizer.location(in: self)) }

    /// On the page, also when the finger is already beside it.
    private func point(at place: CGPoint) -> PDFPoint? {
        guard let editor, let placement else { return nil }
        return placement.pagePoint(at: PDFPoint(place)).moved(inside: editor.page(id).area)
    }

    // MARK: Touching once

    @objc private func tapped() {
        guard let editor, let tool = editor.tool, let point = point(of: tap) else { return }
        switch tool {
        case .select: select(editor.mark(at: point, on: id, tolerance: tolerance), in: editor)
        case .eraser: editor.erase(at: point, on: id, tolerance: tolerance)
        case .text, .note, .stamp, .signature: editor.place(at: point, on: id)
        case .highlight, .underline, .strikeout: markWord(at: point, in: editor)
        case .blackOut:
            if let cover = editor.mark(at: point, on: id, tolerance: 0), cover.isCover {
                editor.delete(cover)
            } else {
                markWord(at: point, in: editor)
            }
        case .pen, .rectangle, .ellipse, .line, .arrow: break
        }
    }

    private func markWord(at point: PDFPoint, in editor: PDFEditor) {
        if let word = paper.word(at: point) { editor.mark([word], on: id) }
    }

    /// Touching the selected mark again opens its words.
    private func select(_ mark: PDFMark?, in editor: PDFEditor) {
        if let mark, mark.id == editor.selection?.id, mark.text != nil {
            editor.question = .change(mark)
        } else {
            editor.select(mark)
        }
    }

    // MARK: Dragging

    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard recognizer === drag else { return true }
        // A second finger changes nothing.
        if drag.numberOfTouches > 0 { return true }
        guard let editor, let tool = editor.tool, let point = point(at: touch.location(in: self)) else { return false }
        start = point
        last = point
        plan = switch tool {
        case .select: grip(at: point, in: editor)
        case .eraser: .eraser
        case .highlight, .underline, .strikeout: .words
        case .blackOut: paper.hasLetter(at: point) ? .words : .shape
        case .rectangle, .ellipse, .line, .arrow: .shape
        case .pen, .text, .note, .stamp, .signature: nil
        }
        return plan != nil
    }

    /// While the finger holds the selected mark, the page stays where it is.
    func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        recognizer === drag && other is UIPanGestureRecognizer
    }

    /// Nil when the finger is neither at a dot nor on the selected mark. Then it moves the page.
    private func grip(at point: PDFPoint, in editor: PDFEditor) -> Movement? {
        guard let selection, selection.canMove else { return nil }
        let reach = 1.8 * tolerance
        let nearest = selection.handles.min { $0.place.distance(to: point) < $1.place.distance(to: point) }
        if let nearest, nearest.place.distance(to: point) <= reach { return .selection(nearest.handle) }
        return selection.area.grown(by: tolerance).contains(point) ? .selection(nil) : nil
    }

    @objc private func dragged() {
        guard let editor, let plan, let point = point(of: drag) else { return stop() }
        switch drag.state {
        case .began:
            movement = plan
            follow(plan, to: point, in: editor, isFirstStep: true)
        case .changed: follow(plan, to: point, in: editor, isFirstStep: false)
        case .ended:
            follow(plan, to: point, in: editor, isFirstStep: false)
            finish(plan, at: point, in: editor)
            stop()
        default: stop()
        }
    }

    private func follow(_ movement: Movement, to point: PDFPoint, in editor: PDFEditor, isFirstStep: Bool) {
        switch movement {
        case .selection(let handle):
            editor.drag(handle, from: start, to: point, isFirstStep: isFirstStep)
            showPicture(movable)
        case .words: showWords(paper.lines(from: start, to: point), color: editor.style.color)
        case .shape: showPicture(editor.shape(from: start, to: point, on: id))
        case .eraser: erase(from: last, to: point, in: editor)
        }
        last = point
    }

    /// A fast finger skips places, but nothing on its way may stay.
    private func erase(from start: PDFPoint, to end: PDFPoint, in editor: PDFEditor) {
        let steps = max(1, (start.distance(to: end) / tolerance).rounded(.up))
        for step in stride(from: 0, through: steps, by: 1) {
            let part = step / steps
            let point = PDFPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part)
            editor.erase(at: point, on: id, tolerance: tolerance / 2)
        }
    }

    private func finish(_ movement: Movement, at point: PDFPoint, in editor: PDFEditor) {
        switch movement {
        case .words: editor.mark(paper.lines(from: start, to: point), on: id)
        case .shape: editor.draw(from: start, to: point, on: id)
        case .selection, .eraser: break
        }
    }

    private func stop() {
        movement = nil
        showWords([], color: .black)
        showPicture(movable)
    }
}

extension PDFPage {
    fileprivate func hasLetter(at point: PDFPoint) -> Bool { characterIndex(at: point.cgPoint) >= 0 }

    /// The text between two places, one area for each line.
    fileprivate func lines(from start: PDFPoint, to end: PDFPoint) -> [PDFArea] {
        areas(of: selection(from: start.cgPoint, to: end.cgPoint))
    }

    fileprivate func word(at point: PDFPoint) -> PDFArea? { areas(of: selectionForWord(at: point.cgPoint)).first }

    private func areas(of selection: PDFSelection?) -> [PDFArea] {
        (selection?.selectionsByLine() ?? []).map { PDFArea($0.bounds(for: self)) }
            .filter { $0.width >= 1 && $0.height >= 1 }
    }
}
