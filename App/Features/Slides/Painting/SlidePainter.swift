import OOXMLCore
import SlideCore
import UIKit

/// Paints slides for the screen, for the small pictures and for PDF files. The context counts in points of the slide
/// from the upper left corner.
struct SlidePainter: Sendable {
    /// What is different while somebody works on the slide.
    struct Options: Equatable, Sendable {
        /// The frames of empty fields, with what the layout says there.
        var showsEmptyFields = false
        /// These follow the finger, or somebody writes in them.
        var hiddenItem: Int?
        var hiddenText: Deck.TextPlace?
        /// Only this one, on nothing.
        var onlyItem: Int?
    }

    let deck: Deck
    let slide: Int
    let pictures: SlidePictures

    func paint(_ scene: SlideScene, in context: CGContext, options: Options = Options()) {
        context.saveGState()
        defer { context.restoreGState() }
        if let only = options.onlyItem {
            if let item = scene.item(only) { paint(item, in: context, options) }
            return
        }
        let area = CGRect(origin: .zero, size: scene.size)
        context.clip(to: area)
        context.setFillColor(UIColor.white.cgColor)
        context.fill(area)
        paint(scene.background, area: area, in: context)
        for item in scene.behind { paint(item, in: context, Options()) }
        for item in scene.items { paint(item, in: context, options) }
    }

    private func paint(_ item: SlideItem, in context: CGContext, _ options: Options) {
        if item.id == options.hiddenItem { return }
        if case .group(let children) = item.content {
            for child in children { paint(child, in: context, options) }
            return
        }
        if item.isEmptyPlaceholder {
            if options.showsEmptyFields { paintField(item, in: context, options) }
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        turn(context, item.frame)
        let hidden = options.hiddenText.flatMap { $0.item == item.id ? $0 : nil }
        paintContent(item, in: context, hidden)
        guard let text = item.text, hidden == nil else { return }
        // Letters are never mirrored, but they stand on their head with the shape.
        if item.frame.isMirrored != item.frame.isUpsideDown || item.frame.isMirrored {
            context.translateBy(x: item.frame.isMirrored ? item.frame.width : 0, y: 0)
            context.scaleBy(x: item.frame.isMirrored ? -1 : 1, y: 1)
        }
        if item.frame.isUpsideDown {
            // Upside down is half a turn for the text.
            context.translateBy(x: item.frame.width, y: 0)
            context.scaleBy(x: -1, y: 1)
        }
        paint(text, area: item.textBox, in: context)
    }

    /// From now on, the upper left corner of the shape is the beginning.
    private func turn(_ context: CGContext, _ frame: SlideFrame) {
        context.translateBy(x: frame.center.x, y: frame.center.y)
        context.rotate(by: frame.rotation * .pi / 180)
        context.scaleBy(x: frame.isMirrored ? -1 : 1, y: frame.isUpsideDown ? -1 : 1)
        context.translateBy(x: -frame.width / 2, y: -frame.height / 2)
    }

    private func paintContent(_ item: SlideItem, in context: CGContext, _ hidden: Deck.TextPlace?) {
        let area = CGRect(origin: .zero, size: item.frame.size)
        switch item.content {
        case .shape: paintShape(item, in: context)
        case .picture(let picture):
            paintShape(item, in: context, picture: picture)
        case .table(let table):
            SlideTablePainter(table: table, painter: self).paint(in: context, hiddenText: hidden)
        case .chart(let part):
            if let chart = deck.chart(part, on: slide) {
                SlideChartPainter(chart: chart, size: item.frame.size).paint(in: context)
            } else {
                paintNotice("Chart", area, in: context)
            }
        case .other(let name): paintNotice(name, area, in: context)
        case .group: break
        }
    }

    // MARK: Notices

    /// Something that the app keeps, but cannot show.
    func paintNotice(_ name: String, _ area: CGRect, in context: CGContext) {
        context.setFillColor(UIColor(white: 0.93, alpha: 1).cgColor)
        context.fill(area)
        context.setStrokeColor(UIColor(white: 0.7, alpha: 1).cgColor)
        context.setLineWidth(1)
        context.stroke(area.insetBy(dx: 0.5, dy: 0.5))
        paintSmall(name, area, in: context)
    }

    private func paintSmall(_ words: String, _ area: CGRect, in context: CGContext) {
        var look = SlideRunLook()
        look.color = SlideColor(0x5E6762)
        look.size = min(max(area.height / 8, 8), 16)
        var paragraph = SlideParagraph(), text = SlideText()
        paragraph.runs = [SlideRun(text: words, look: look)]
        paragraph.alignment = .center
        text.paragraphs = [paragraph]
        text.anchor = .middle
        paint(text, area: area, in: context)
    }

    private func paintField(_ item: SlideItem, in context: CGContext, _ options: Options) {
        context.saveGState()
        defer { context.restoreGState() }
        turn(context, item.frame)
        let area = CGRect(origin: .zero, size: item.frame.size)
        context.setStrokeColor(UIColor(white: 0.55, alpha: 1).cgColor)
        context.setLineWidth(0.75)
        context.setLineDash(phase: 0, lengths: [4, 3])
        context.stroke(area)
        guard options.hiddenText?.item != item.id, var prompt = item.placeholder?.prompt, !prompt.isEmpty else {
            return
        }
        // The words of the layout are paler than those of the user.
        for index in prompt.paragraphs.indices {
            for run in prompt.paragraphs[index].runs.indices {
                prompt.paragraphs[index].runs[run].look.color.opacity *= 0.55
            }
        }
        paint(prompt, area: area, in: context)
    }

    // MARK: Text

    /// - Parameter area: from the upper left corner of the shape, with the space around the text.
    func paint(_ text: SlideText, area: CGRect, in context: CGContext) {
        guard !text.isEmpty else { return }
        context.saveGState()
        defer { context.restoreGState() }
        var size = area.size
        switch text.direction {
        case .normal: context.translateBy(x: area.minX, y: area.minY)
        case .down:
            context.translateBy(x: area.maxX, y: area.minY)
            context.rotate(by: .pi / 2)
            size = CGSize(width: size.height, height: size.width)
        case .up:
            context.translateBy(x: area.minX, y: area.maxY)
            context.rotate(by: -.pi / 2)
            size = CGSize(width: size.height, height: size.width)
        }
        let place = SlideTextPlace(text, size: size)
        place.layout.draw(in: context, at: place.start)
    }
}
