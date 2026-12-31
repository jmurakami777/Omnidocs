import FormulaCore
import SheetCore
import UIKit

/// The cells of a sheet, with the names of the columns and rows. A scroll view without any content lies over them. It
/// only tells how far the user has scrolled, and the grid draws what belongs there.
final class SheetGrid: UIView {
    /// What the screen shows at the moment.
    struct Content {
        let shown: ShownSheet
        let selection: SheetSelection
        let edit: SheetEdit?
        /// The chosen chart or picture.
        let object: Int?
        let zoom: Double
        /// What was copied from this sheet.
        let copied: CellRange?
    }

    let model: SheetModel
    let keyboard: SheetKeyboard
    /// Opens a list or a question over the sheet.
    let present: (SheetDialog) -> Void

    let scroll = UIScrollView()
    private let panes = SheetGeometry.Pane.allCases.map { SheetPaneView(pane: $0) }
    private let columnNames = SheetHeaderView(isColumns: true), rowNumbers = SheetHeaderView(isColumns: false)
    private let corner = UIView(), frozenLines = CAShapeLayer(), sizeLine = CAShapeLayer()
    /// What is being typed, over its cell.
    private let typed = SheetTypedLabel()
    private var objectViews: [Int: SheetObjectView] = [:]
    private var tiles: SheetTiles?

    private(set) var content: Content?
    var geometry = SheetGeometry(columns: SheetAxis.empty, rows: SheetAxis.empty)
    private var offsets: [Int: CGPoint] = [:]
    var isZooming = false

    // What the fingers do, see SheetGrid+Touches.
    var drag: Drag?
    var touchStart = CGPoint.zero
    var isMouse = false
    var isFilling = false { didSet { layoutCells() } }
    var target: CellRange?
    var scroller: CADisplayLink?
    var lastTap: (cell: CellPosition, time: ContinuousClock.Instant)?
    var menu: UIEditMenuInteraction?
    /// See SheetGrid+Accessibility.
    var elements: [Any]?

    init(model: SheetModel, keyboard: SheetKeyboard, present: @escaping (SheetDialog) -> Void) {
        self.model = model
        self.keyboard = keyboard
        self.present = present
        super.init(frame: .zero)
        backgroundColor = .systemBackground
        clipsToBounds = true
        tiles = SheetTiles { [weak self] pane in self?.panes[pane.rawValue].tiles }
        panes.forEach(addSubview)
        frozenLines.fillColor = UIColor(rgb: 0x9AA39C).cgColor
        sizeLine.fillColor = SheetMarksView.green.cgColor
        layer.addSublayer(frozenLines)
        corner.backgroundColor = .secondarySystemBackground
        corner.isUserInteractionEnabled = false
        for view in [columnNames, rowNumbers, corner] { addSubview(view) }
        layer.addSublayer(sizeLine)
        addScroll()
        addTouches()
        registerForTraitChanges([UITraitDisplayScale.self]) { (grid: SheetGrid, _: UITraitCollection) in
            grid.layoutCells()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // iOS allows these only here, and not in an extension.

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if let answer = shouldDrag(recognizer) { return answer }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    // The menu beside the finger asks the grid first, and the text field knows what to do.

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(cut(_:)), #selector(copy(_:)): content?.object == nil
        case #selector(paste(_:)): UIPasteboard.general.hasStrings
        default: super.canPerformAction(action, withSender: sender)
        }
    }

    override func cut(_ sender: Any?) { Task { await keyboard.clipboard.copy(isCut: true) } }
    override func copy(_ sender: Any?) { Task { await keyboard.clipboard.copy(isCut: false) } }
    override func paste(_ sender: Any?) { Task { await keyboard.clipboard.paste() } }

    override var isAccessibilityElement: Bool {
        get { false }
        set {}
    }

    override var accessibilityElements: [Any]? {
        get {
            if elements == nil { elements = makeElements() }
            return elements
        }
        set {}
    }

    private func addScroll() {
        scroll.backgroundColor = .clear
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.bounces = false
        scroll.delegate = self
        scroll.delaysContentTouches = false
        scroll.keyboardDismissMode = .none
        scroll.scrollsToTop = false
        addSubview(scroll)
    }

    // MARK: Showing

    func show(_ content: Content) {
        let old = self.content
        self.content = content
        let shown = content.shown, sheet = shown.sheet, isOther = old?.shown.sheet.id != sheet.id
        if isOther, let old { offsets[old.shown.sheet.id] = geometry.offset }
        geometry.columns = shown.columns
        geometry.rows = shown.rows
        geometry.frozen = sheet.frozen
        if !isZooming { geometry.zoom = content.zoom }
        if isOther {
            showObjects()
            isFilling = false
            geometry.offset = offsets[sheet.id] ?? .zero
            updateSize()
            scroll.contentOffset = geometry.offset
        } else {
            updateSize()
        }
        layoutCells()
        if let old, !isOther { follow(from: old, to: content) }
    }

    /// Keeps the cell on the screen when a key has moved the selection, or the keyboard has come.
    private func follow(from old: Content, to new: Content) {
        if new.edit != nil, old.edit == nil { return reveal(new.selection.active) }
        guard drag == nil, new.edit == nil, new.selection != old.selection, !new.selection.isWhole else { return }
        let selection = new.selection
        if selection.active != old.selection.active || selection.range == old.selection.range {
            return reveal(selection.active)
        }
        // The side that has moved.
        let range = selection.range, before = old.selection.range
        reveal(CellPosition(
            row: range.rows.lowerBound != before.rows.lowerBound ? range.rows.lowerBound : range.rows.upperBound,
            column: range.columns.lowerBound != before.columns.lowerBound
                ? range.columns.lowerBound : range.columns.upperBound
        ))
    }

    func reveal(_ cell: CellPosition) {
        let offset = geometry.offset(toShow: cell)
        if offset != geometry.offset { moveTo(offset) }
    }

    func moveTo(_ offset: CGPoint) {
        // First, so that the sheet is long enough.
        geometry.offset = offset
        updateSize()
        let most = CGPoint(
            x: max(scroll.contentSize.width - bounds.width, 0), y: max(scroll.contentSize.height - bounds.height, 0)
        )
        geometry.offset = CGPoint(x: min(max(offset.x, 0), most.x), y: min(max(offset.y, 0), most.y))
        scroll.contentOffset = geometry.offset
        layoutCells()
    }

    private func updateSize() {
        guard let content, bounds.width > 0 else { return }
        let size = geometry.content(for: content.shown.sheet.grid.extent, content.selection.range)
        if scroll.contentSize != size { scroll.contentSize = size }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard geometry.size != bounds.size else { return }
        geometry.size = bounds.size
        scroll.frame = bounds
        updateSize()
        layoutCells()
        // The keyboard can cover the cell.
        if let edit = content?.edit, edit.sheet == content?.shown.sheet.id { reveal(edit.cell) }
    }

    /// Puts everything where it belongs. Called with every step of scrolling.
    func layoutCells() {
        // VoiceOver can ask before the grid has a size, and must not keep that answer.
        elements = nil
        guard let content, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let origin = geometry.origin, marks = marks(content)
        for pane in panes { pane.show(geometry, marks) }
        columnNames.frame = CGRect(x: 0, y: 0, width: bounds.width, height: origin.y)
        rowNumbers.frame = CGRect(x: 0, y: 0, width: origin.x, height: bounds.height)
        corner.frame = CGRect(origin: .zero, size: CGSize(width: origin.x, height: origin.y))
        columnNames.show(geometry, content.selection)
        rowNumbers.show(geometry, content.selection)
        scroll.verticalScrollIndicatorInsets.top = origin.y
        scroll.horizontalScrollIndicatorInsets.left = origin.x
        let fixed = geometry.frozenSize, lines = CGMutablePath()
        let (x, y) = (origin.x + fixed.width - 0.5, origin.y + fixed.height - 0.5)
        if fixed.width > 0 { lines.addRect(CGRect(x: x, y: 0, width: 1, height: bounds.height)) }
        if fixed.height > 0 { lines.addRect(CGRect(x: 0, y: y, width: bounds.width, height: 1)) }
        frozenLines.path = lines
        layoutObjects(content)
        layoutTyped(content)
        tiles?.update(geometry, content.shown, scale: max(traitCollection.displayScale, 1), isZooming: isZooming)
    }

    private func marks(_ content: Content) -> SheetMarksView.Marks {
        let selection = content.selection, active = content.shown.box(of: selection.active)
        let mentions = content.edit?.mentions(on: content.shown.sheet) ?? []
        return SheetMarksView.Marks(
            selection: selection, active: active, mentions: mentions, copied: content.copied, target: target,
            handles: content.object == nil ? handledRange : nil, isFilling: isFilling
        )
    }

    /// The cells whose corners can be moved with a finger.
    var handledRange: CellRange? {
        guard let content else { return nil }
        guard let edit = content.edit else { return content.selection.isWhole ? nil : content.selection.range }
        return edit.mentions(on: content.shown.sheet).first { $0.isPointed && $0.isHere }?.range
    }

    /// The line that shows how wide a column or how high a row becomes.
    func showSizeLine(_ frame: CGRect?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sizeLine.path = frame.map { CGPath(rect: $0, transform: nil) }
        CATransaction.commit()
    }

    // MARK: Typing

    private func layoutTyped(_ content: Content) {
        guard let edit = content.edit, edit.sheet == content.shown.sheet.id,
            let pane = pane(of: edit.cell) else {
            typed.removeFromSuperview()
            return
        }
        if typed.superview !== pane { pane.addSubview(typed) }
        let look = content.shown.book.styles[look: content.shown.sheet.look(at: edit.cell)]
        let cell = local(geometry.box(of: content.shown.box(of: edit.cell)), in: pane)
        typed.show(edit, look, zoom: geometry.zoom, cell: cell, room: pane.bounds.width)
    }

    /// The part of the screen in which a cell belongs.
    private func pane(of cell: CellPosition) -> SheetPaneView? {
        let fixed = geometry.frozenSize
        let isLeft = fixed.width > 0 && cell.column < geometry.frozen.columns
        let isUpper = fixed.height > 0 && cell.row < geometry.frozen.rows
        let pane: SheetGeometry.Pane = isLeft ? (isUpper ? .corner : .left) : (isUpper ? .top : .body)
        return panes[pane.rawValue]
    }

    private func local(_ box: CGRect, in pane: SheetPaneView) -> CGRect {
        let start = geometry.start(of: pane.pane)
        return box.offsetBy(dx: -start.x, dy: -start.y)
    }

    // MARK: Charts and pictures

    private func showObjects() {
        for view in objectViews.values { view.removeFromSuperview() }
        objectViews = [:]
    }

    private func layoutObjects(_ content: Content) {
        let shown = content.shown
        for id in Array(objectViews.keys) where !shown.objects.contains(where: { $0.id == id }) {
            objectViews.removeValue(forKey: id)?.removeFromSuperview()
        }
        for object in shown.objects {
            guard let pane = pane(of: object.place.start.cell) else { continue }
            let frame = local(geometry.box(of: box(of: object, in: shown)), in: pane)
            // Far away ones are not worth the work.
            guard frame.intersects(pane.bounds.insetBy(dx: -200, dy: -200)) else {
                objectViews.removeValue(forKey: object.id)?.removeFromSuperview()
                continue
            }
            let view = objectViews[object.id] ?? SheetObjectView()
            objectViews[object.id] = view
            if view.superview !== pane.objects { pane.objects.addSubview(view) }
            view.frame = frame
            view.isChosen = content.object == object.id
            view.show(object, in: shown, zoom: geometry.zoom)
        }
    }

    /// Also while a finger moves it.
    func box(of object: SheetObject, in shown: ShownSheet) -> SheetBox {
        if case .object(object.id, let box, _, _) = drag { return box }
        return object.place.box(columns: shown.columns, rows: shown.rows)
    }

    /// The uppermost one at a point of the screen.
    func object(at point: CGPoint) -> SheetObject? {
        guard let content, point.x > geometry.origin.x, point.y > geometry.origin.y else { return nil }
        return content.shown.objects.last { object in
            frame(of: object, in: content.shown).map { $0.contains(point) } ?? false
        }
    }

    /// On the screen.
    func frame(of object: SheetObject, in shown: ShownSheet) -> CGRect? {
        guard let pane = pane(of: object.place.start.cell) else { return nil }
        return geometry.frame(of: geometry.box(of: box(of: object, in: shown)), in: pane.pane)
    }
}

extension SheetGrid: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard geometry.offset != scrollView.contentOffset else { return }
        geometry.offset = scrollView.contentOffset
        updateSize()
        layoutCells()
    }
}

extension SheetAxis {
    static let empty = SheetAxis(count: 1, standard: 15, sizes: [])
}

/// Shows what is being typed at the place where it will be. The text field itself is above the sheet.
private final class SheetTypedLabel: UILabel {
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        textColor = .black
        numberOfLines = 0
        layer.borderWidth = 2
        layer.borderColor = SheetMarksView.green.cgColor
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(_ edit: SheetEdit, _ look: CellLook, zoom: Double, cell: CGRect, room: Double) {
        font = SheetText.font(look, zoom: zoom)
        text = edit.text
        let margin = 3 * zoom
        // As wide as the text needs, up to the edge of the screen.
        let most = max(room - max(cell.minX, 0) - 4, cell.width)
        let size = sizeThatFits(CGSize(width: most - 2 * margin, height: .greatestFiniteMagnitude))
        frame = CGRect(
            x: cell.minX, y: cell.minY, width: min(max(size.width + 2 * margin, cell.width), most),
            height: max(size.height + 2, cell.height)
        )
    }

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.insetBy(dx: 4, dy: 0))
    }
}
