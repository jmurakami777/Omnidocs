import FormulaCore
import SheetCore
import UIKit

/// What lies over the cells of a part of the screen: the chosen cells, and the frames that belong to typing.
final class SheetMarksView: UIView {
    struct Marks: Equatable {
        var selection: SheetSelection
        /// The cell where typing goes, with all cells that are merged with it.
        var active: SheetBox
        var mentions: [SheetMention] = []
        /// What was copied.
        var copied: CellRange?
        /// Where the chosen cells go on.
        var target: CellRange?
        var handles: CellRange?
        var isFilling = false
    }

    static let green = UIColor(rgb: 0x1C7A3B)
    static let mentionColors: [UIColor] = [0x2563EB, 0xC2410C, 0x7E22CE, 0x0F766E, 0xBE123C, 0x4D7C0F].map {
        UIColor(rgb: $0)
    }
    static let handleSize = 11.0
    /// How far the frames go on outside of what can be seen, so that no line is at its edge.
    private static let beside = 12.0

    private let fill = CAShapeLayer(), border = CAShapeLayer(), copied = CAShapeLayer(), target = CAShapeLayer()
    private let handles = CAShapeLayer()
    private var frames: [CAShapeLayer] = []
    private let pane: SheetGeometry.Pane

    init(pane: SheetGeometry.Pane) {
        self.pane = pane
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        fill.fillColor = Self.green.withAlphaComponent(0.12).cgColor
        fill.fillRule = .evenOdd
        for line in [border, copied, target] {
            line.fillColor = nil
            line.strokeColor = Self.green.cgColor
            line.lineWidth = 2
        }
        copied.lineDashPattern = [6, 4]
        target.lineDashPattern = [2, 3]
        handles.fillColor = Self.green.cgColor
        handles.strokeColor = UIColor.white.cgColor
        handles.lineWidth = 1.5
        for one in [fill, border, copied, target, handles] { layer.addSublayer(one) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ marks: Marks, _ geometry: SheetGeometry) {
        let start = geometry.start(of: pane), room = bounds.insetBy(dx: -Self.beside, dy: -Self.beside)
        // Only the part near the screen, because a whole column is longer than what a layer can draw exactly.
        func local(_ box: CGRect) -> CGRect? {
            let part = box.offsetBy(dx: -start.x, dy: -start.y).intersection(room)
            return part.isNull ? nil : part
        }
        let chosen = local(geometry.box(of: marks.selection.range)), active = local(geometry.box(of: marks.active))
        let isMore = marks.selection.range.count > 1 && geometry.box(of: marks.selection.range)
            != geometry.box(of: marks.active)
        fill.path = isMore ? Self.path([chosen, active]) : nil
        border.path = Self.path([chosen.map { $0.insetBy(dx: -0.5, dy: -0.5) }])
        copied.path = Self.path([marks.copied.flatMap { local(geometry.box(of: $0)) }])
        target.path = Self.path([marks.target.flatMap { local(geometry.box(of: $0)) }])
        show(marks.mentions.filter(\.isHere)) { local(geometry.box(of: $0)) }
        let ends = marks.handles.map(geometry.box).map { box in
            [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY)]
        } ?? []
        let path = CGMutablePath(), size = Self.handleSize
        for end in marks.isFilling ? ends.suffix(1) : ends[...] {
            let center = CGPoint(x: end.x - start.x, y: end.y - start.y)
            guard room.contains(center) else { continue }
            let knob = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
            if marks.isFilling { path.addRect(knob) } else { path.addEllipse(in: knob) }
        }
        handles.path = path
    }

    private func show(_ mentions: [SheetMention], _ local: (CellRange) -> CGRect?) {
        while frames.count < mentions.count {
            let frame = CAShapeLayer()
            frame.lineWidth = 2
            layer.insertSublayer(frame, below: handles)
            frames.append(frame)
        }
        for (index, frame) in frames.enumerated() {
            guard index < mentions.count else {
                frame.path = nil
                continue
            }
            let mention = mentions[index], color = Self.mentionColors[mention.color % Self.mentionColors.count]
            frame.path = Self.path([local(mention.range)])
            frame.strokeColor = color.cgColor
            frame.fillColor = color.withAlphaComponent(mention.isPointed ? 0.2 : 0.1).cgColor
        }
    }

    private static func path(_ boxes: [CGRect?]) -> CGPath {
        let path = CGMutablePath()
        for case let box? in boxes { path.addRect(box) }
        return path
    }
}
