import PDFCore
import PDFEngine
import PDFKit
import UIKit

/// Lies over one page. It shows what is selected or just being made, and takes the touches while a tool is in use.
/// Nothing of it belongs to the file.
final class PDFPageOverlay: UIView {
    /// What a finger that moves over the page is doing.
    enum Movement {
        /// Moves the selected mark, or changes its size when it holds one of the dots.
        case selection(PDFHandle?)
        case words, shape, eraser
    }

    /// PDFKit needs a moment until it shows a mark itself.
    private static let pause = Duration.milliseconds(400)
    /// On the screen, in points.
    private static let dot = 6.0, gap = 5.0

    let id: PDFPageID
    let paper: PDFPage
    private(set) var editor: PDFEditor?
    /// Points on the screen for one unit of this view.
    private(set) var zoom = 1.0

    // For the touches, which have a file of their own.
    let tap = UITapGestureRecognizer(), drag = UIPanGestureRecognizer()
    /// What the finger is going to do as soon as it moves, and what it does.
    var plan: Movement?, movement: Movement?
    var start = PDFPoint(x: 0, y: 0), last = PDFPoint(x: 0, y: 0)

    /// The selected mark, or a shape that is not finished yet.
    private var picture: PDFMarkView?
    private let words = CAShapeLayer(), outline = CAShapeLayer(), dots = CAShapeLayer()
    private var pen: PDFPen?
    private let everyTouch: [NSNumber]

    init(_ paper: PDFPage, id: PDFPageID) {
        self.paper = paper
        self.id = id
        everyTouch = drag.allowedTouchTypes
        super.init(frame: .zero)
        backgroundColor = .clear
        for sign in [words, outline, dots] {
            // Above the views, which are added later.
            sign.zPosition = 1
            layer.addSublayer(sign)
        }
        outline.fillColor = nil
        dots.fillColor = UIColor.white.cgColor
        followTouches()
    }

    /// Only for storyboards, which the app does not use.
    required init?(coder: NSCoder) { return nil }

    /// PDFKit turns this view together with the page. In here the page always stands upright.
    var placement: PDFPlacement? {
        editor.map { PDFPlacement(PDFContents.Page(area: $0.page(id).area), width: bounds.width) }
    }

    /// How far beside a mark a finger can be, in the units of the page.
    var tolerance: Double { 12 / (zoom * (placement?.scale ?? 1)) }

    // MARK: Showing

    /// - Parameter needsPencil: only the Apple Pencil draws, and fingers move the page.
    func show(_ editor: PDFEditor?, needsPencil: Bool) {
        self.editor = editor
        measureZoom()
        if movement == nil { showPicture(movable) }
        showSelection()
        showPen(needsPencil: needsPencil)
        // The canvas of the pen has its own way to follow a finger.
        tap.isEnabled = editor?.tool != .pen
        drag.isEnabled = editor?.tool != .pen
        let isOnlyForPencil = needsPencil && editor?.tool != .select
        drag.allowedTouchTypes = isOnlyForPencil ? [UITouch.TouchType.pencil.rawValue as NSNumber] : everyTouch
    }

    /// The size of the dots and the sharpness of the pictures depend on it.
    func zoomChanged() {
        measureZoom()
        guard let placement else { return }
        if let picture { picture.show(picture.mark, placement, pixels: pixels) }
        showSelection()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        pen?.canvas.frame = bounds
        zoomChanged()
    }

    /// The selected mark, if it is on this page.
    var selection: PDFMark? { editor?.selection.flatMap { $0.page == id ? $0 : nil } }
    /// Marks of words stay on the page while they are selected, because the letters have to shine through.
    var movable: PDFMark? { selection.flatMap { $0.canMove ? $0 : nil } }

    private var pixels: Double { zoom * max(1, traitCollection.displayScale) }

    private func measureZoom() {
        guard let window else { return }
        let start = convert(CGPoint.zero, to: window), end = convert(CGPoint(x: 100, y: 0), to: window)
        zoom = max(0.01, hypot(end.x - start.x, end.y - start.y) / 100)
    }

    /// Draws a mark that PDFKit does not show at the moment.
    func showPicture(_ mark: PDFMark?) {
        guard let mark, let placement else {
            if let picture { remove(picture) }
            return picture = nil
        }
        if let picture, picture.mark.id == mark.id || movement != nil {
            if picture.mark != mark { picture.show(mark, placement, pixels: pixels) }
            return
        }
        if let picture { remove(picture) }
        let view = PDFMarkView(mark, placement, pixels: pixels)
        addSubview(view)
        picture = view
    }

    /// At once when the mark is gone. Otherwise it stays until PDFKit has drawn it.
    private func remove(_ view: PDFMarkView) {
        guard let editor, editor.marks(on: id).contains(where: view.mark.looksLike) else {
            return view.removeFromSuperview()
        }
        view.isAccessibilityElement = false
        Task {
            try? await Task.sleep(for: Self.pause)
            view.removeFromSuperview()
        }
    }

    /// Shows the words under the finger before they are marked.
    func showWords(_ areas: [PDFArea], color: PDFColor) {
        withoutAnimation {
            let path = CGMutablePath()
            if let placement { path.addRects(areas.map { placement.place(of: $0).rect }) }
            words.path = path
            words.fillColor = UIColor(color.with(opacity: 0.35)).cgColor
        }
    }

    private func showSelection() {
        withoutAnimation {
            guard let selection, let placement else {
                outline.path = nil
                dots.path = nil
                return
            }
            let unit = 1 / zoom, accent = tintColor.cgColor
            let room = placement.place(of: selection.frame).rect.insetBy(dx: -Self.gap * unit, dy: -Self.gap * unit)
            outline.path = CGPath(roundedRect: room, cornerWidth: 3 * unit, cornerHeight: 3 * unit, transform: nil)
            outline.strokeColor = accent
            outline.lineWidth = 1.5 * unit
            outline.lineDashPattern = [5 * unit, 3 * unit].map { NSNumber(value: $0) }
            let path = CGMutablePath(), size = Self.dot * unit
            for handle in selection.handles {
                let place = placement.place(of: handle.place).cgPoint
                path.addEllipse(in: CGRect(x: place.x - size, y: place.y - size, width: 2 * size, height: 2 * size))
            }
            dots.path = path
            dots.strokeColor = accent
            dots.lineWidth = 2 * unit
        }
    }

    private func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }

    // MARK: Pen

    private func showPen(needsPencil: Bool) {
        guard let editor, let placement, editor.tool == .pen else {
            pen?.canvas.removeFromSuperview()
            return pen = nil
        }
        let pen = pen ?? PDFPen { [weak self] points in self?.draw(points) }
        if self.pen == nil {
            pen.canvas.frame = bounds
            addSubview(pen.canvas)
            self.pen = pen
        }
        let style = editor.style
        pen.use(style.color, width: style.size * placement.scale, needsPencil: needsPencil)
    }

    private func draw(_ points: [CGPoint]) {
        guard let placement else { return }
        editor?.draw([points.map { placement.pagePoint(at: PDFPoint($0)) }], on: id)
    }
}
