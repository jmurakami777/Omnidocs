import SlideCore
import UIKit

/// One slide that somebody can change: touch, move, pull, turn, write.
final class SlideCanvas: UIScrollView {
    struct Content {
        let deck: Deck
        let slide: Int
        let scene: SlideScene
        let item: Int?
        let typing: SlideTyping?
    }

    /// What a finger holds.
    struct Drag {
        let item: SlideItem
        let handle: SlideHandle?
        /// Where the finger has begun, on the slide.
        let from: CGPoint
        var frame: SlideFrame
        var guides = SlideGuides()
    }

    /// Everything that the picture depends on.
    private struct Painted: Equatable {
        let scene: SlideScene
        let options: SlidePainter.Options
        let width: Double
    }

    private static let margin = 16.0
    private static let mostZoom = 6.0

    let model: SlideModel
    private let pictures: SlidePictures
    private(set) var content: Content?
    let stage = UIView()
    private let picture = UIImageView()
    /// The thing that moves. It lies above everything else until the finger lets go.
    private let floating = UIImageView()
    private let marks = SlideMarksView()
    private(set) var text: SlideTextView?

    /// 1: the whole slide has room.
    private var zoom = 1.0
    private var arranged = CGSize.zero
    private var painted: Painted?
    private var painting: Task<Void, Never>?
    private var lifting: Task<Void, Never>?
    var drag: Drag?
    /// The new place is on its way into the presentation. Until then the old picture must not come back.
    private var isSettling = false
    private var elements: [SlideItemElement] = []

    init(model: SlideModel, pictures: SlidePictures) {
        self.model = model
        self.pictures = pictures
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        bouncesZoom = true
        accessibilityIdentifier = "slide-canvas"
        stage.backgroundColor = .white
        stage.layer.shadowColor = UIColor.black.cgColor
        stage.layer.shadowOpacity = 0.16
        stage.layer.shadowRadius = 5
        stage.layer.shadowOffset = CGSize(width: 0, height: 1)
        for view in [picture, floating, marks] { stage.addSubview(view) }
        floating.isHidden = true
        addSubview(stage)
        addGestures()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// Points of the screen for each point of the slide.
    var scale: Double {
        guard let width = content?.scene.size.width, width > 0 else { return 1 }
        return Double(stage.bounds.width) / width
    }

    // MARK: Showing

    func show(_ content: Content) {
        let isOther = content.slide != self.content?.slide || content.scene.size != self.content?.scene.size
        self.content = content
        if isOther { arrange() }
        showText()
        paint()
        showMarks()
        showElements()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != arranged { arrange() }
    }

    /// The slide stands in the middle, as large as possible.
    private func arrange() {
        arranged = bounds.size
        guard let size = content?.scene.size, size.width > 0, size.height > 0, bounds.width > 40, bounds.height > 40
        else { return }
        let room = CGSize(width: bounds.width - 2 * Self.margin, height: bounds.height - 2 * Self.margin)
        let scale = min(room.width / size.width, room.height / size.height) * zoom
        let new = CGSize(width: size.width * scale, height: size.height * scale)
        stage.frame = CGRect(
            x: max((bounds.width - new.width) / 2, Self.margin), y: max((bounds.height - new.height) / 2, Self.margin),
            width: new.width, height: new.height
        )
        contentSize = CGSize(
            width: max(new.width + 2 * Self.margin, bounds.width),
            height: max(new.height + 2 * Self.margin, bounds.height)
        )
        minimumZoomScale = 1 / zoom
        maximumZoomScale = Self.mostZoom / zoom
        picture.frame = stage.bounds
        marks.frame = stage.bounds.insetBy(dx: -SlideMarksView.edge, dy: -SlideMarksView.edge)
        stage.layer.shadowPath = CGPath(rect: stage.bounds, transform: nil)
        showText()
        paint()
        showMarks()
        showElements()
    }

    private func paint() {
        guard let content, stage.bounds.width > 0, drag == nil, !isSettling else { return }
        let options = SlidePainter.Options(showsEmptyFields: true, hiddenText: content.typing?.place)
        let new = Painted(scene: content.scene, options: options, width: Double(stage.bounds.width))
        guard new != painted else { return }
        painted = new
        painting?.cancel()
        painting = Task { [weak self, pictures, sharpness] in
            let image = await SlideRenderer.image(
                content.deck, content.slide, scene: content.scene, width: new.width, scale: sharpness,
                pictures: pictures, options: options
            )
            guard !Task.isCancelled, let self, let image, drag == nil else { return }
            picture.image = image
            floating.isHidden = true
        }
    }

    /// Pictures larger than this need too much memory.
    private var sharpness: Double {
        let own = Double(traitCollection.displayScale)
        return min(own, max(3_200 / Double(max(stage.bounds.width, 1)), 1))
    }

    func showMarks() {
        guard let content, let item = content.item.flatMap({ content.scene.item($0) }) else {
            return marks.show(nil, scale: scale)
        }
        var frame = drag?.frame ?? item.frame
        // Long texts make a table higher than its frame says.
        if drag == nil, case .table(let table) = item.content {
            frame.height = SlideTablePainter.heights(of: table).reduce(0, +)
        }
        marks.show(.init(
            frame: frame, isLine: item.isConnector, isTyping: content.typing != nil, guides: drag?.guides ?? .init()
        ), scale: scale)
    }

    // MARK: Writing

    private func showText() {
        guard let content, let typing = content.typing, let area = area(of: typing, in: content.scene) else {
            // Nobody writes any more, so the keyboard can go.
            return removeText()
        }
        // Another shape gets a view of its own. The old one still has the old letters.
        if let text, !text.isFor(typing) { removeText() }
        let view = text ?? SlideTextView(model: model, typing: typing)
        let place = SlideTextPlace(typing.shown, size: area.box.size), zoom = scale
        view.contentScaleFactor = sharpness
        view.show(typing, zoom: zoom * place.scale)
        arrange(view, typing.shown, area, zoom)
        guard text == nil else { return }
        text = view
        stage.insertSubview(view, belowSubview: marks)
        view.becomeFirstResponder()
    }

    private func removeText() {
        guard let old = text else { return }
        text = nil
        // It must not tell the model that somebody has stopped writing.
        old.delegate = nil
        old.resignFirstResponder()
        old.removeFromSuperview()
    }

    /// The frame that is turned, and the place of the text in it.
    private func area(of typing: SlideTyping, in scene: SlideScene) -> (frame: SlideFrame, box: CGRect)? {
        guard let item = scene.item(typing.place.item) else { return nil }
        guard case .cell(_, let row, let column) = typing.place else {
            let isEmpty = item.textBox.width <= 0 || item.textBox.height < 0
            return (item.frame, isEmpty ? CGRect(origin: .zero, size: item.frame.size) : item.textBox)
        }
        guard case .table(let table) = item.content, table.cells.indices.contains(row),
            table.cells[row].indices.contains(column) else { return nil }
        let heights = SlideTablePainter.heights(of: table)
        return (item.frame, SlideTablePainter.area(row: row, column: column, of: table, heights: heights))
    }

    private func arrange(
        _ view: SlideTextView, _ text: SlideText, _ area: (frame: SlideFrame, box: CGRect), _ zoom: Double
    ) {
        var width = Double(area.box.width)
        if !text.wraps {
            width = max(width, SlideTextLayout(text, width: width).width + text.insets.left + text.insets.right + 4)
        }
        view.transform = .identity
        view.textContainerInset = UIEdgeInsets(
            top: text.insets.top * zoom, left: text.insets.left * zoom, bottom: 0, right: text.insets.right * zoom
        )
        view.bounds.size.width = width * zoom
        let lines = view.linesHeight / zoom, needed = lines + text.insets.top + text.insets.bottom
        let height = max(Double(area.box.height), needed)
        // A long text grows away from the side at which it stands.
        let share = switch text.anchor {
        case .top: 0.0
        case .middle: 0.5
        case .bottom: 1.0
        }
        view.textContainerInset.top = (text.insets.top + (height - needed) * share) * zoom
        view.bounds.size = CGSize(width: width * zoom, height: height * zoom)
        let middle = CGPoint(
            x: Double(area.box.midX), y: Double(area.box.minY) + (Double(area.box.height) - height) * share + height / 2
        )
        // From the turned frame to the slide.
        let (across, down) = (Double(middle.x) - area.frame.width / 2, Double(middle.y) - area.frame.height / 2)
        let half = (max(area.frame.width / 2, 0.01), max(area.frame.height / 2, 0.01))
        let center = area.frame.place(across / half.0, down / half.1)
        view.center = CGPoint(x: center.x * zoom, y: center.y * zoom)
        let turn = area.frame.rotation + (area.frame.isUpsideDown ? 180 : 0)
        if turn != 0 { view.transform = CGAffineTransform(rotationAngle: turn * .pi / 180) }
        view.setNeedsLayout()
    }

    // MARK: Moving

    /// Paints the thing and the slide without it, so that it can follow the finger.
    func lift(_ item: SlideItem) {
        guard let content else { return }
        painting?.cancel()
        painted = nil
        let width = Double(stage.bounds.width), sharpness = sharpness
        lifting?.cancel()
        lifting = Task { [weak self, pictures] in
            async let rest = SlideRenderer.image(
                content.deck, content.slide, scene: content.scene, width: width, scale: sharpness, pictures: pictures,
                options: .init(showsEmptyFields: true, hiddenItem: item.id)
            )
            async let alone = SlideRenderer.image(
                content.deck, content.slide, scene: content.scene, width: width, scale: sharpness, pictures: pictures,
                options: .init(showsEmptyFields: true, onlyItem: item.id)
            )
            let (back, front) = await (rest, alone)
            guard !Task.isCancelled, let self, let back, let front, drag != nil || isSettling else { return }
            picture.image = back
            floating.image = front
            floating.transform = .identity
            floating.frame = stage.bounds
            floating.isHidden = false
            follow()
        }
    }

    /// The painted thing takes the place, the size and the angle of the frame.
    func follow() {
        guard let drag, !floating.isHidden else { return }
        // The end of a line is drawn by the marks.
        if drag.item.isConnector, drag.handle != nil { return floating.isHidden = true }
        let old = drag.item.frame, new = drag.frame, scale = scale
        let middle = CGPoint(x: stage.bounds.midX, y: stage.bounds.midY)
        let step = CGAffineTransform(translationX: middle.x, y: middle.y)
            .concatenating(.init(translationX: -old.center.x * scale, y: -old.center.y * scale))
            .concatenating(.init(rotationAngle: -old.rotation * .pi / 180))
            .concatenating(.init(
                scaleX: old.width > 0 ? new.width / old.width : 1, y: old.height > 0 ? new.height / old.height : 1
            ))
            .concatenating(.init(rotationAngle: new.rotation * .pi / 180))
            .concatenating(.init(translationX: new.center.x * scale, y: new.center.y * scale))
            .concatenating(.init(translationX: -middle.x, y: -middle.y))
        floating.transform = step
    }

    func drop() {
        guard let drag else { return }
        isSettling = true
        Task {
            await model.setFrame(drag.frame, of: drag.item.id)
            self.drag = nil
            isSettling = false
            // SwiftUI has perhaps shown it already, while the old picture was still held back.
            refresh()
        }
    }

    private func refresh() {
        guard let deck = model.deck, let scene = model.scene else { return }
        show(Content(deck: deck, slide: model.slide, scene: scene, item: model.item, typing: model.typing))
    }

    // MARK: Keys

    override var canBecomeFirstResponder: Bool { text == nil }

    override func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer.name == "pull", let pan = recognizer as? UIPanGestureRecognizer else {
            return super.gestureRecognizerShouldBegin(recognizer)
        }
        return canPull(pan)
    }

    override var keyCommands: [UIKeyCommand]? {
        // While somebody writes, all keys belong to the text.
        guard text == nil else { return nil }
        let inputs = [
            UIKeyCommand.inputLeftArrow, UIKeyCommand.inputRightArrow, UIKeyCommand.inputUpArrow,
            UIKeyCommand.inputDownArrow, UIKeyCommand.inputDelete, "\u{8}", UIKeyCommand.inputEscape, UIKeyCommand.inputPageUp,
            UIKeyCommand.inputPageDown, "\r",
        ]
        return inputs.map { input in
            let command = UIKeyCommand(input: input, modifierFlags: [], action: #selector(pressed))
            command.wantsPriorityOverSystemBehavior = true
            return command
        }
    }

    @objc private func pressed(_ command: UIKeyCommand) {
        guard let input = command.input else { return }
        Task { await run(input) }
    }

    private func run(_ input: String) async {
        let steps = [
            UIKeyCommand.inputLeftArrow: (-1.0, 0.0), UIKeyCommand.inputRightArrow: (1, 0),
            UIKeyCommand.inputUpArrow: (0, -1), UIKeyCommand.inputDownArrow: (0, 1),
        ]
        if let step = steps[input], model.item != nil { return await model.nudge(step.0 * 4, step.1 * 4) }
        switch input {
        case UIKeyCommand.inputDelete, "\u{8}": await model.deleteItem()
        case UIKeyCommand.inputEscape: model.item = nil
        case "\r": if let item = model.chosen, item.takesText { await model.beginTyping(.shape(item.id)) }
        case UIKeyCommand.inputPageUp, UIKeyCommand.inputUpArrow, UIKeyCommand.inputLeftArrow:
            await model.goOn(by: -1)
        default: await model.goOn(by: 1)
        }
    }

    // MARK: Accessibility

    private func showElements() {
        guard let content else { return }
        elements = content.scene.items.map { item in
            let element = SlideItemElement(accessibilityContainer: stage)
            element.accessibilityLabel = item.spoken
            element.accessibilityIdentifier = "item.\(item.id)"
            element.accessibilityTraits = content.item == item.id ? [.button, .selected] : .button
            let area = item.frame.bounds
            element.accessibilityFrameInContainerSpace = CGRect(
                x: area.minX * scale, y: area.minY * scale, width: max(area.width * scale, 10),
                height: max(area.height * scale, 10)
            )
            element.touch = { [weak self] in self?.touch(item, at: item.frame.center) }
            return element
        }
        // While somebody writes, only the text matters.
        stage.accessibilityElements = text.map { [$0] } ?? elements
    }
}

extension SlideCanvas: UIScrollViewDelegate {
    func viewForZooming(in scrollView: UIScrollView) -> UIView? { stage }

    /// The slide is painted anew in its new size. Otherwise it would not be sharp.
    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        guard scale != 1 else { return }
        let place = contentOffset
        changeZoom(to: zoom * Double(scale))
        contentOffset = CGPoint(
            x: min(max(place.x, 0), contentSize.width - bounds.width),
            y: min(max(place.y, 0), contentSize.height - bounds.height)
        )
    }

    private func changeZoom(to new: Double) {
        zoom = min(max(new, 1), Self.mostZoom)
        (minimumZoomScale, maximumZoomScale) = (0.1, 10)
        zoomScale = 1
        arrange()
    }
}
