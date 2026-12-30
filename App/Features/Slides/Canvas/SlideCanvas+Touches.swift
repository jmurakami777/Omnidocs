import SlideCore
import UIKit

/// Fingers, the pencil and the keys of a keyboard.
extension SlideCanvas {
    private static let reach = 24.0
    /// How near other edges attract a shape.
    private static let snap = 6.0

    func addGestures() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        let pull = UIPanGestureRecognizer(target: self, action: #selector(pulled))
        pull.maximumNumberOfTouches = 1
        pull.delegate = self
        pull.name = "pull"
        addGestureRecognizer(pull)
        // Without a thing under the finger, the slide itself moves.
        panGestureRecognizer.require(toFail: pull)
    }

    private func place(of recognizer: UIGestureRecognizer) -> CGPoint {
        let point = recognizer.location(in: stage)
        return CGPoint(x: Double(point.x) / scale, y: Double(point.y) / scale)
    }

    // MARK: Touching

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let point = place(of: recognizer)
        touch(content?.scene.item(at: point, reach: Self.reach / scale), at: point)
    }

    /// The first touch chooses, the second one writes. Empty fields wait for a text already.
    func touch(_ item: SlideItem?, at point: CGPoint) {
        guard let content else { return }
        guard let item else {
            model.item = nil
            Task { await model.endTyping() }
            becomeFirstResponder()
            return
        }
        let isSecond = content.item == item.id
        if case .table(let table) = item.content, isSecond || content.typing != nil {
            let heights = SlideTablePainter.heights(of: table)
            if let cell = SlideScene.cell(at: point, of: table, in: item.frame, heights: heights) {
                Task { await model.beginTyping(.cell(item.id, row: cell.row, column: cell.column)) }
                return
            }
        }
        if item.takesText, isSecond || item.isEmptyPlaceholder {
            Task { await model.beginTyping(.shape(item.id)) }
            return
        }
        Task {
            await model.endTyping()
            model.item = item.id
        }
        becomeFirstResponder()
    }

    // MARK: Pulling

    /// What a finger at this place would move.
    private func target(at point: CGPoint) -> (item: SlideItem, handle: SlideHandle?)? {
        guard let content, content.typing == nil else { return nil }
        if let item = content.item.flatMap({ content.scene.item($0) }) {
            let marks = SlideMarksView.Marks(frame: item.frame, isLine: item.isConnector)
            let near = SlideMarksView.places(of: marks, scale: scale)
                .map { ($0.handle, hypot($0.place.x - point.x, $0.place.y - point.y) * scale) }
                .filter { $0.1 < Self.reach }
                .min { $0.1 < $1.1 }
            // In a small shape the points must not cover its middle.
            let isSmall = min(item.frame.width, item.frame.height) * scale < 40 && !item.isConnector
            if let near, !(isSmall && item.frame.contains(point)) { return (item, near.0) }
            if item.frame.contains(point, margin: item.isThin ? Self.reach / scale : 0) { return (item, nil) }
        }
        return content.scene.item(at: point, reach: Self.reach / scale).map { ($0, nil) }
    }

    @objc private func pulled(_ recognizer: UIPanGestureRecognizer) {
        let point = place(of: recognizer), step = recognizer.translation(in: stage)
        switch recognizer.state {
        case .began:
            let from = CGPoint(x: Double(point.x) - Double(step.x) / scale, y: Double(point.y) - Double(step.y) / scale)
            guard let target = target(at: from) else { return }
            drag = Drag(item: target.item, handle: target.handle, from: from, frame: target.item.frame)
            model.item = target.item.id
            lift(target.item)
        case .changed:
            guard let drag else { return }
            self.drag = moved(drag, to: point)
            follow()
            showMarks()
        case .ended: drop()
        case .cancelled, .failed:
            guard let old = drag else { return }
            // It goes back to where it was.
            drag?.frame = old.item.frame
            drop()
        default: break
        }
    }

    private func moved(_ drag: Drag, to point: CGPoint) -> Drag {
        var drag = drag
        let old = drag.item.frame
        drag.guides = SlideGuides()
        if let handle = drag.handle {
            if drag.item.isConnector {
                let ends = old.lineEnds
                drag.frame = handle == .topLeft ? .line(from: point, to: ends.end) : .line(from: ends.start, to: point)
            } else {
                drag.frame = old.pulled(handle, to: point, keepsShape: drag.item.keepsShape)
            }
            return drag
        }
        let frame = old.moved(by: CGSize(width: point.x - drag.from.x, height: point.y - drag.from.y))
        guard let content else { return drag }
        let others = content.scene.items.filter { $0.id != drag.item.id }.map(\.frame.bounds)
        (drag.frame, drag.guides) = SlideGuides.snapped(
            frame, to: others, on: content.scene.size, reach: Self.snap / scale
        )
        return drag
    }
}

extension SlideItem {
    /// Nobody wants to have a face that is too wide.
    fileprivate var keepsShape: Bool { if case .picture = content { true } else { false } }
}

extension SlideCanvas: UIGestureRecognizerDelegate {
    /// Whether there is something under the finger that can be moved.
    func canPull(_ pan: UIPanGestureRecognizer) -> Bool {
        guard drag == nil else { return false }
        let point = place(of: pan), step = pan.translation(in: stage)
        let from = CGPoint(x: Double(point.x) - Double(step.x) / scale, y: Double(point.y) - Double(step.y) / scale)
        return target(at: from) != nil
    }

    /// Touches in the text belong to the text.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let text, let view = touch.view else { return true }
        return !view.isDescendant(of: text)
    }
}
