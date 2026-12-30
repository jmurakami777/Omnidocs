import OOXMLCore
import SlideCore
import UIKit

/// What the file says about some letters. The keyboard gives it to every new letter beside them.
private final class SlideLetterMark: NSObject {
    let properties: XMLElement?
    let field: XMLElement?

    init(_ properties: XMLElement?, field: XMLElement? = nil) {
        self.properties = properties
        self.field = field
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? SlideLetterMark else { return false }
        return properties == other.properties && field == other.field
    }

    override var hash: Int { properties.hashValue }
}

private final class SlideParagraphMark: NSObject {
    let properties: XMLElement?

    init(_ properties: XMLElement?) { self.properties = properties }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? SlideParagraphMark).map { $0.properties == properties } ?? false
    }

    override var hash: Int { properties.hashValue }
}

private extension NSAttributedString.Key {
    static let slideLetters = NSAttributedString.Key("OmniDocsSlideLetters")
    static let slideParagraph = NSAttributedString.Key("OmniDocsSlideParagraph")
}

/// Somebody writes on the slide. It looks like the painted text, at the same place.
final class SlideTextView: UITextView {
    private let model: SlideModel
    private let slide: Int
    private let place: Deck.TextPlace
    private let storage = NSTextStorage()
    private let signs = SlideSignsView()
    private var revision = -1
    private var zoom = 0.0
    private var shown: SlideText?
    private var isShowing = false

    init(model: SlideModel, typing: SlideTyping) {
        self.model = model
        (slide, place) = (typing.slide, typing.place)
        let layout = NSLayoutManager(), container = NSTextContainer()
        // The text view does not hold it.
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        super.init(frame: .zero, textContainer: container)
        isScrollEnabled = false
        backgroundColor = .clear
        clipsToBounds = false
        // The letters say which colors they have, also in dark mode.
        overrideUserInterfaceStyle = .light
        accessibilityIdentifier = "slide-text"
        accessibilityLabel = "Text on the slide"
        delegate = self
        signs.isUserInteractionEnabled = false
        signs.backgroundColor = .clear
        signs.contentMode = .redraw
        addSubview(signs)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    // MARK: Showing

    func isFor(_ typing: SlideTyping) -> Bool { typing.slide == slide && typing.place == place }

    /// - Parameter zoom: points of the screen for each point of the letters.
    func show(_ typing: SlideTyping, zoom: Double) {
        let isChanged = typing.revision != revision || zoom != self.zoom
        shown = typing.shown
        signs.show(typing.shown, zoom: zoom, in: self)
        // Half a Korean letter would get lost.
        guard isChanged, markedTextRange == nil else { return }
        (revision, self.zoom) = (typing.revision, zoom)
        isShowing = true
        defer { isShowing = false }
        let new = attributed(typing)
        if storage.string == new.string {
            storage.beginEditing()
            new.enumerateAttributes(in: NSRange(location: 0, length: new.length)) { attributes, range, _ in
                storage.setAttributes(attributes, range: range)
            }
            storage.endEditing()
        } else {
            storage.setAttributedString(new)
        }
        let wanted = NSRange(location: typing.selection.lowerBound, length: typing.selection.count)
        if selectedRange != wanted, wanted.upperBound <= storage.length { selectedRange = wanted }
        typingAttributes = nextAttributes(typing)
    }

    private func attributed(_ typing: SlideTyping) -> NSAttributedString {
        let all = NSMutableAttributedString(), paragraphs = typing.text.paragraphs
        for (index, paragraph) in paragraphs.enumerated() {
            let look = typing.shown.paragraphs.indices.contains(index) ? typing.shown.paragraphs[index] : nil
            let start = all.length
            for (place, run) in paragraph.runs.enumerated() {
                let known = look.flatMap { $0.runs.indices.contains(place) ? $0.runs[place].look : $0.endLook }
                var attributes = letters(known ?? SlideRunLook(), run.properties)
                if case .field(let field) = run.kind {
                    attributes[.slideLetters] = SlideLetterMark(run.properties, field: field)
                }
                let text = run.kind == .line ? SlideTextEdit.lineBreak : run.text
                all.append(NSAttributedString(string: text, attributes: attributes))
            }
            if index < paragraphs.count - 1 {
                let attributes = letters(look?.endLook ?? SlideRunLook(), paragraph.end)
                all.append(NSAttributedString(string: "\n", attributes: attributes))
            }
            all.addAttributes(
                paragraphAttributes(look ?? SlideParagraph(), paragraph.properties),
                range: NSRange(location: start, length: all.length - start)
            )
        }
        return all
    }

    private func letters(_ look: SlideRunLook, _ properties: XMLElement?) -> [NSAttributedString.Key: Any] {
        var attributes = SlideTextLayout.attributes(look, scale: zoom)
        if look.isStruck { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if let marker = look.marker { attributes[.backgroundColor] = UIColor(marker) }
        attributes[.slideLetters] = SlideLetterMark(properties)
        return attributes
    }

    private func paragraphAttributes(
        _ look: SlideParagraph, _ properties: XMLElement?
    ) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle()
        style.alignment = switch look.alignment {
        case .left: .left
        case .center: .center
        case .right: .right
        case .justified: .justified
        }
        style.headIndent = look.margin * zoom
        style.firstLineHeadIndent = max(look.margin + (look.bullet == nil ? look.indent : 0), 0) * zoom
        switch look.lineSpacing {
        case .share(let share): style.lineHeightMultiple = share
        case .points(let points):
            style.minimumLineHeight = points * zoom
            style.maximumLineHeight = points * zoom
        }
        func space(_ spacing: SlideParagraph.Spacing) -> Double {
            switch spacing {
            case .share(let share): share * look.endLook.size * 1.2 * zoom
            case .points(let points): points * zoom
            }
        }
        style.paragraphSpacingBefore = space(look.before)
        style.paragraphSpacing = space(look.after)
        return [.paragraphStyle: style, .slideParagraph: SlideParagraphMark(properties)]
    }

    /// For the letter that comes next.
    private func nextAttributes(_ typing: SlideTyping) -> [NSAttributedString.Key: Any] {
        let place = typing.selection.lowerBound, look = typing.shown.look(at: place)
        let properties = typing.next ?? typing.text.properties(at: place)
        var paragraph: XMLElement?, start = 0
        for one in typing.text.paragraphs {
            paragraph = one.properties
            start += one.runs.reduce(1) { $0 + ($1.kind == .line ? 1 : $1.text.utf16.count) }
            if place < start { break }
        }
        return letters(model.letters ?? look?.run ?? SlideRunLook(), properties)
            .merging(paragraphAttributes(look?.paragraph ?? SlideParagraph(), paragraph)) { $1 }
    }

    // MARK: Reading

    private func read() -> SlideTextEdit {
        var pieces: [SlideTextEdit.Piece] = []
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, range, _ in
            let letters = attributes[.slideLetters] as? SlideLetterMark
            pieces.append(.init(
                text: (storage.string as NSString).substring(with: range), properties: letters?.properties,
                field: letters?.field, paragraph: (attributes[.slideParagraph] as? SlideParagraphMark)?.properties
            ))
        }
        let next = typingAttributes
        // Only an empty line at the end needs its own look. Otherwise it stays as it was.
        let isOpen = storage.length == 0 || storage.string.hasSuffix("\n")
        let last = isOpen ? (next[.slideLetters] as? SlideLetterMark)?.properties
            : model.typing?.text.paragraphs.last?.end
        return SlideTextEdit(
            pieces: pieces, paragraph: (next[.slideParagraph] as? SlideParagraphMark)?.properties, end: last
        )
    }

    fileprivate func report() {
        guard !isShowing, model.typing != nil else { return }
        let range = selectedRange
        model.typed(read(), selection: range.lowerBound..<range.upperBound)
    }

    // MARK: Keys

    /// Only words. Looks from other apps would not fit to the slide.
    override func paste(_ sender: Any?) {
        guard let words = UIPasteboard.general.string else { return }
        insertText(words.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"))
    }

    override var keyCommands: [UIKeyCommand]? {
        let escape = UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(finish))
        return (super.keyCommands ?? []) + [escape]
    }

    @objc private func finish() { Task { await model.endTyping() } }

    // MARK: Size

    /// The height of the lines, without the space around them.
    var linesHeight: Double {
        layoutManager.ensureLayout(for: textContainer)
        return Double(layoutManager.usedRect(for: textContainer).height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        signs.frame = bounds
        sendSubviewToBack(signs)
    }
}

extension SlideTextView: UITextViewDelegate {
    func textViewDidChange(_ textView: UITextView) { report() }
    func textViewDidChangeSelection(_ textView: UITextView) { report() }

    /// The keyboard of an iPad has a key that closes it.
    func textViewDidEndEditing(_ textView: UITextView) { Task { await model.endTyping() } }
}

/// The signs and numbers of lists. They are no letters, so nobody can delete them.
private final class SlideSignsView: UIView {
    private var text: SlideText?
    private var zoom = 1.0
    private weak var view: SlideTextView?

    func show(_ text: SlideText, zoom: Double, in view: SlideTextView) {
        (self.text, self.zoom, self.view) = (text, zoom, view)
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let text, let view else { return }
        let layout = view.layoutManager, inset = view.textContainerInset, all = view.textStorage.length
        var start = 0
        for paragraph in text.paragraphs {
            defer { start += paragraph.runs.reduce(1) { $0 + ($1.kind == .line ? 1 : $1.text.utf16.count) } }
            guard let bullet = paragraph.bullet, start <= all else { continue }
            let line: CGRect, baseline: CGFloat
            if start < all {
                let glyph = layout.glyphIndexForCharacter(at: start)
                line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                baseline = line.minY + layout.location(forGlyphAt: glyph).y
            } else {
                line = layout.extraLineFragmentRect
                let font = SlideTextLayout.font(paragraph.endLook, scale: zoom)
                baseline = line.minY + font.ascender
            }
            let font = SlideTextLayout.font(bullet.look, scale: zoom)
            let place = CGPoint(
                x: inset.left + max(paragraph.margin + paragraph.indent, 0) * zoom,
                y: inset.top + baseline - font.ascender
            )
            let words = NSAttributedString(
                string: bullet.text, attributes: SlideTextLayout.attributes(bullet.look, scale: zoom)
            )
            words.draw(at: place)
        }
    }
}
