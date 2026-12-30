import CoreText
import SlideCore
import UIKit

/// A text divided into lines, as PowerPoint does it. All sizes are points of the slide.
struct SlideTextLayout {
    struct Line {
        let line: CTLine
        /// Where the letters begin and stand, from the upper left corner of the text.
        var x: Double
        let baseline: Double
        let bullet: (line: CTLine, x: Double)?
    }

    private(set) var lines: [Line] = []
    /// Without the space around the text.
    private(set) var height = 0.0
    private(set) var width = 0.0

    /// An inch, as in PowerPoint.
    private static let tab = 72.0

    private let room: Double
    private let wraps: Bool
    private let scale: Double
    private let closeness: Double

    /// - Parameters:
    ///   - width: the room without the space around the text.
    ///   - scale: how much smaller all letters are.
    ///   - closeness: 1, or less when the lines are closer.
    init(_ text: SlideText, width: Double, scale: Double = 1, closeness: Double = 1) {
        room = max(width, 1)
        wraps = text.wraps
        self.scale = scale
        self.closeness = closeness
        for (index, paragraph) in text.paragraphs.enumerated() { add(paragraph, isFirst: index == 0) }
        // Lines that do not wrap stand around the middle of the shape, or at its side.
        if text.isCentered {
            let step = (room - self.width) / 2
            for index in lines.indices { lines[index].x += step }
        }
    }

    private mutating func add(_ paragraph: SlideParagraph, isFirst: Bool) {
        let string = Self.string(paragraph.runs, scale: scale)
        let endFont = Self.font(paragraph.endLook, scale: scale)
        if !isFirst { height += space(paragraph.before, endFont) }
        guard string.length > 0 else {
            height += lineHeight(paragraph, endFont.ascender - endFont.descender + max(endFont.leading, 0))
            height += space(paragraph.after, endFont)
            return
        }
        let bullet = paragraph.bullet.map { bullet in
            CTLineCreateWithAttributedString(
                NSAttributedString(string: bullet.text, attributes: Self.attributes(bullet.look, scale: scale))
            )
        }
        let setter = CTTypesetterCreateWithAttributedString(string)
        let end = string.length
        var place = 0, isStart = true
        while place < end {
            var start = paragraph.margin + (isStart && bullet == nil ? paragraph.indent : 0)
            if isStart, let bullet {
                // A long number moves the text to the right.
                start = max(start, paragraph.margin + paragraph.indent + Self.width(of: bullet) + 2)
            }
            let most = wraps ? max(room - start, 1) : .greatestFiniteMagnitude
            let count = max(CTTypesetterSuggestLineBreak(setter, place, most), 1)
            var line = CTTypesetterCreateLine(setter, CFRange(location: place, length: count))
            let isLast = place + count >= end
            let isBroken = string.attributedSubstring(from: NSRange(location: place + count - 1, length: 1))
                .string == SlideTextEdit.lineBreak
            if paragraph.alignment == .justified, wraps, !isLast, !isBroken {
                line = CTLineCreateJustifiedLine(line, 1, most) ?? line
            }
            append(line, start, paragraph, isStart ? bullet : nil)
            place += count
            isStart = false
            // After a break at the very end there is one more line.
            if isLast, isBroken { height += lineHeight(paragraph, endFont.lineHeight) }
        }
        height += space(paragraph.after, endFont)
    }

    private mutating func append(_ line: CTLine, _ start: Double, _ paragraph: SlideParagraph, _ bullet: CTLine?) {
        var ascent: CGFloat = 0, descent: CGFloat = 0, leading: CGFloat = 0
        let all = CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        let own = all - CTLineGetTrailingWhitespaceWidth(line)
        let high = lineHeight(paragraph, Double(ascent + descent + max(leading, 0)))
        // A shape that does not wrap has as much room as the text needs, on both sides.
        let step = switch paragraph.alignment {
        case .center: (room - start - own) / 2
        case .right: room - start - own
        default: 0.0
        }
        lines.append(Line(
            line: line, x: start + step, baseline: height + high - Double(descent),
            bullet: bullet.map { ($0, paragraph.margin + paragraph.indent + step) }
        ))
        width = max(width, start + own)
        height += high
    }

    private func lineHeight(_ paragraph: SlideParagraph, _ own: Double) -> Double {
        switch paragraph.lineSpacing {
        case .share(let share): own * share * closeness
        case .points(let points): points * scale
        }
    }

    private func space(_ spacing: SlideParagraph.Spacing, _ font: UIFont) -> Double {
        switch spacing {
        case .share(let share): Double(font.lineHeight) * share * closeness
        case .points(let points): points * scale * closeness
        }
    }

    private static func width(of line: CTLine) -> Double { CTLineGetTypographicBounds(line, nil, nil, nil) }

    // MARK: Letters

    /// Marks and lines through the letters are painted by hand, because Core Text does not know them.
    static let marker = NSAttributedString.Key("OmniDocsMarker")
    static let strike = NSAttributedString.Key("OmniDocsStrike")

    private static func string(_ runs: [SlideRun], scale: Double) -> NSAttributedString {
        let all = NSMutableAttributedString()
        for run in runs {
            var look = run.look, text = run.kind == .line ? SlideTextEdit.lineBreak : run.text
            if look.capitals != .none { text = text.uppercased() }
            if look.capitals == .small { look.size *= 0.8 }
            all.append(NSAttributedString(string: text, attributes: attributes(look, scale: scale)))
        }
        let tabs = NSMutableParagraphStyle()
        tabs.defaultTabInterval = tab
        tabs.tabStops = []
        all.addAttribute(.paragraphStyle, value: tabs, range: NSRange(location: 0, length: all.length))
        return all
    }

    static func font(_ look: SlideRunLook, scale: Double) -> UIFont {
        // Raised and lowered letters are smaller.
        let size = max(look.size * scale * (look.baseline == 0 ? 1 : 0.66), 0.5)
        return OfficeFont.font(look.font, size: size, isBold: look.isBold, isItalic: look.isItalic)
    }

    static func attributes(_ look: SlideRunLook, scale: Double) -> [NSAttributedString.Key: Any] {
        let color = UIColor(look.color)
        var attributes: [NSAttributedString.Key: Any] = [
            .font: font(look, scale: scale), .foregroundColor: color,
            // Core Text looks for the color under a name of its own.
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color.cgColor,
        ]
        if look.isUnderlined { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if look.baseline != 0 { attributes[.baselineOffset] = look.baseline * look.size * scale }
        if look.spacing != 0 { attributes[.kern] = look.spacing * scale }
        if let color = look.marker { attributes[marker] = UIColor(color) }
        if look.isStruck { attributes[strike] = color }
        return attributes
    }

    // MARK: Painting

    /// - Parameter place: the upper left corner of the text. The context counts from above.
    func draw(in context: CGContext, at place: CGPoint) {
        for line in lines {
            let start = CGPoint(x: place.x + line.x, y: place.y + line.baseline)
            Self.paint(line.line, in: context, at: start)
            if let bullet = line.bullet {
                Self.paint(bullet.line, in: context, at: CGPoint(x: place.x + bullet.x, y: start.y))
            }
        }
    }

    private static func paint(_ line: CTLine, in context: CGContext, at start: CGPoint) {
        context.saveGState()
        defer { context.restoreGState() }
        // Letters count from below.
        context.translateBy(x: start.x, y: start.y)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        context.textPosition = .zero
        let runs = CTLineGetGlyphRuns(line) as? [CTRun] ?? []
        for run in runs { paint(marker, of: run, in: context) }
        CTLineDraw(line, context)
        for run in runs { paint(strike, of: run, in: context) }
    }

    private static func paint(_ key: NSAttributedString.Key, of run: CTRun, in context: CGContext) {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        guard let color = attributes[key.rawValue] as? UIColor, CTRunGetGlyphCount(run) > 0 else { return }
        var ascent: CGFloat = 0, descent: CGFloat = 0, first = CGPoint.zero
        let whole = CFRange(location: 0, length: 0)
        let width = CTRunGetTypographicBounds(run, whole, &ascent, &descent, nil)
        CTRunGetPositions(run, CFRange(location: 0, length: 1), &first)
        context.setFillColor(color.cgColor)
        let area = key == marker
            ? CGRect(x: first.x, y: first.y - descent, width: width, height: ascent + descent)
            : CGRect(x: first.x, y: first.y + ascent * 0.32, width: width, height: max(ascent * 0.07, 0.5))
        context.fill(area)
    }
}

extension UIColor {
    convenience init(_ color: SlideColor) {
        self.init(
            red: CGFloat(color.rgb >> 16 & 0xFF) / 255, green: CGFloat(color.rgb >> 8 & 0xFF) / 255,
            blue: CGFloat(color.rgb & 0xFF) / 255, alpha: color.opacity
        )
    }
}

// MARK: Texts in shapes

/// Where the text of a shape stands and how large its letters are.
struct SlideTextPlace {
    let layout: SlideTextLayout
    /// The upper left corner, from the corner of the turned area.
    let start: CGPoint
    let scale: Double
    let closeness: Double

    /// - Parameter size: of the area for the text. For lines that go down, width and height are changed already.
    init(_ text: SlideText, size: CGSize) {
        let width = size.width - text.insets.left - text.insets.right
        var (scale, closeness) = (1.0, 1.0)
        if case .smaller(let saved, let lines) = text.fit { (scale, closeness) = (saved, lines) }
        var layout = SlideTextLayout(text, width: width, scale: scale, closeness: closeness)
        let high = size.height - text.insets.top - text.insets.bottom
        // Letters of this device can be larger than those of the author.
        if case .smaller = text.fit, layout.height > high + 1, high > 4 {
            let found = Self.fit(text, size: size, from: scale)
            (scale, closeness) = (found, Self.closeness(for: found))
            layout = SlideTextLayout(text, width: width, scale: scale, closeness: closeness)
        }
        let step = switch text.anchor {
        case .top: 0.0
        case .middle: (high - layout.height) / 2
        case .bottom: high - layout.height
        }
        self.layout = layout
        self.scale = scale
        self.closeness = closeness
        start = CGPoint(x: text.insets.left, y: text.insets.top + step)
    }

    static func closeness(for scale: Double) -> Double { scale < 0.7 ? 0.8 : scale < 0.9 ? 0.9 : 1 }

    /// The largest letters for which there is room.
    static func fit(_ text: SlideText, size: CGSize, from largest: Double = 1) -> Double {
        let width = size.width - text.insets.left - text.insets.right
        let high = size.height - text.insets.top - text.insets.bottom
        func hasRoom(_ scale: Double) -> Bool {
            SlideTextLayout(text, width: width, scale: scale, closeness: closeness(for: scale)).height <= high + 1
        }
        guard high > 4, !hasRoom(largest) else { return largest }
        // In steps of 2.5 percent, as PowerPoint. A quarter is the smallest.
        var low = 10, top = Int((largest * 40).rounded(.up))
        while top - low > 1 {
            let middle = (low + top) / 2
            if hasRoom(Double(middle) / 40) { low = middle } else { top = middle }
        }
        return Double(low) / 40
    }

    static func height(_ text: SlideText, size: CGSize) -> Double {
        let layout = SlideTextLayout(text, width: size.width - text.insets.left - text.insets.right)
        return layout.height + text.insets.top + text.insets.bottom
    }
}

extension SlideMeasure {
    static let device = SlideMeasure { SlideTextPlace.height($0, size: $1) } fit: { SlideTextPlace.fit($0, size: $1) }
}
