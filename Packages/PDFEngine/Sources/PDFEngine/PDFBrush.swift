#if canImport(UIKit)
import CoreText
import ImageIO
import PDFCore
import UIKit

extension PDFMark {
    /// Draws the mark in the units and directions of its page, as something that lies over it.
    public func draw(in context: CGContext) { PDFBrush(context: context, isOverPage: true).draw(.mark(self)) }
}

/// Draws in the units and directions of a PDF page. The screen and the file use the same code, so that a mark
/// looks the same after it was saved.
struct PDFBrush {
    let context: CGContext
    /// On the screen, a mark is drawn into a picture of its own, and cannot mix its colour with the page.
    var isOverPage = false

    func draw(_ look: PDFLook) {
        context.saveGState()
        switch look {
        case .mark(let mark): draw(mark)
        case .field(let field): draw(field)
        case .words(let words, _): for word in words { draw(word) }
        case .image(let data, let area): draw(data, in: area)
        }
        context.restoreGState()
    }

    /// Turns the coordinates, so that something upright fills the area. Returns the area in these coordinates.
    func stand(in area: PDFArea, turn: Int) -> PDFArea {
        let isSideways = turn % 180 != 0
        let width = isSideways ? area.height : area.width, height = isSideways ? area.width : area.height
        context.translateBy(x: area.center.x, y: area.center.y)
        context.rotate(by: Double(turn) * .pi / 180)
        return PDFArea(x: -width / 2, y: -height / 2, width: width, height: height)
    }

    // MARK: Marks

    private func draw(_ mark: PDFMark) {
        let color = mark.color.cgColor, inside = mark.area.grown(by: -mark.lineWidth / 2).rect
        context.setFillColor(color)
        context.setStrokeColor(color)
        context.setLineWidth(mark.lineWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch mark.content {
        case .highlight(let areas):
            if isOverPage {
                context.setAlpha(0.5)
            } else {
                // The words stay as dark as they are.
                context.setBlendMode(.multiply)
            }
            context.fill(areas.map { $0.rect })
        case .underline(let areas): context.fill(areas.map { strip(along: $0, at: 0.02, turn: mark.turn) })
        case .strikeout(let areas): context.fill(areas.map { strip(along: $0, at: 0.4, turn: mark.turn) })
        case .note: drawNote(in: mark.area)
        case .text(let text, let size):
            let box = stand(in: mark.area, turn: mark.turn)
            PDFLetters(text, font: .helvetica(size: size), color: mark.color).draw(in: box, context)
        case .rectangle: context.stroke(inside)
        case .ellipse: context.strokeEllipse(in: inside)
        case .line(let start, let end, let hasArrow):
            let head = hasArrow ? mark.arrowLength : 0
            drawLine(from: mark.area.point(at: start), to: mark.area.point(at: end), head: head)
        case .drawing(let strokes): for stroke in strokes { draw(stroke, in: mark.area) }
        case .stamp(let text): drawStamp(text, in: stand(in: mark.area, turn: mark.turn), color: mark.color)
        case .cover(let areas): drawCovers(areas)
        case .other: break
        }
    }

    /// The words are still there, so they stay readable until they are removed.
    private func drawCovers(_ areas: [PDFArea]) {
        context.setFillColor(PDFColor.black.with(opacity: 0.35).cgColor)
        context.setStrokeColor(PDFColor.red.cgColor)
        context.setLineWidth(1)
        for area in areas {
            context.fill(area.rect)
            context.stroke(area.grown(by: -0.5).rect)
        }
    }

    /// A thin strip along a line of text. `part` counts from the lower edge of the letters.
    private func strip(along area: PDFArea, at part: Double, turn: Int) -> CGRect {
        let height = turn % 180 == 0 ? area.height : area.width
        let thickness = max(0.7, height * 0.07), distance = height * part
        return switch turn {
        case 90: CGRect(x: area.right - distance - thickness, y: area.y, width: thickness, height: area.height)
        case 180: CGRect(x: area.x, y: area.top - distance - thickness, width: area.width, height: thickness)
        case 270: CGRect(x: area.x + distance, y: area.y, width: thickness, height: area.height)
        default: CGRect(x: area.x, y: area.y + distance, width: area.width, height: thickness)
        }
    }

    private func drawLine(from start: PDFPoint, to end: PDFPoint, head: Double) {
        context.addLines(between: [start.cgPoint, end.cgPoint])
        if head > 0 {
            let direction = atan2(end.y - start.y, end.x - start.x)
            let ends = [-0.5, 0.5].map { side in
                CGPoint(x: end.x - head * cos(direction + side), y: end.y - head * sin(direction + side))
            }
            context.addLines(between: [ends[0], end.cgPoint, ends[1]])
        }
        context.strokePath()
    }

    /// From the middle of two points to the middle of the next two, so that nobody sees the corners.
    private func draw(_ stroke: PDFStroke, in area: PDFArea) {
        let points = stroke.points.map { area.point(at: $0) }
        guard let first = points.first, let last = points.last else { return }
        context.setLineWidth(stroke.width * area.width)
        context.move(to: first.cgPoint)
        for (point, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            let middle = CGPoint(x: (point.x + next.x) / 2, y: (point.y + next.y) / 2)
            context.addQuadCurve(to: middle, control: point.cgPoint)
        }
        // With round ends, a line without a length is a dot.
        context.addLine(to: last.cgPoint)
        context.strokePath()
    }

    /// A sheet of paper with some lines on it.
    private func drawNote(in area: PDFArea) {
        let edge = area.width * 0.06, sheet = area.grown(by: -edge)
        addRoundedBox(sheet)
        context.setStrokeColor(PDFColor.black.with(opacity: 0.65).cgColor)
        context.setLineWidth(edge)
        context.drawPath(using: .fillStroke)
        for row in 1...3 {
            let y = sheet.y + sheet.height * Double(row) / 4
            // The last line of a text is shorter than the others.
            let end = row == 1 ? sheet.center.x : sheet.right - 3 * edge
            context.addLines(between: [CGPoint(x: sheet.x + 3 * edge, y: y), CGPoint(x: end, y: y)])
        }
        context.strokePath()
    }

    private func drawStamp(_ text: String, in box: PDFArea, color: PDFColor) {
        let edge = max(1, box.height * 0.07)
        context.setLineWidth(edge)
        addRoundedBox(box.grown(by: -edge / 2))
        context.strokePath()
        let room = box.grown(x: -3 * edge, y: -edge)
        // The width of the text in letters of the size 1.
        let width = PDFLetters(text, font: .helvetica(size: 100, isBold: true), color: color).width / 100
        let size = min(room.height * 0.7, room.width / max(width, 0.1))
        guard size > 0 else { return }
        let font = CTFont.helvetica(size: size, isBold: true)
        let letters = PDFLetters(text, font: font, color: color)
        letters.drawLine(x: box.center.x - letters.width / 2, y: box.center.y - font.drop, context)
    }

    private func addRoundedBox(_ box: PDFArea) {
        let corner = min(box.width, box.height) * 0.15
        guard corner > 0 else { return }
        context.addPath(CGPath(roundedRect: box.rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
    }

    // MARK: Scanned pages

    /// Nobody sees the word, but it can be found and copied. It is as long as the one in the picture.
    private func draw(_ word: PDFWord) {
        guard word.corners.count == 4, !word.text.isEmpty else { return }
        let start = word.corners[0], end = word.corners[1]
        let width = start.distance(to: end), height = start.distance(to: word.corners[3])
        let font = CTFont.helvetica(size: max(height, 1)), letters = PDFLetters(word.text, font: font, color: .black)
        let natural = letters.width
        guard width > 0, height > 0, natural > 0 else { return }
        context.saveGState()
        context.translateBy(x: start.x, y: start.y)
        context.rotate(by: atan2(end.y - start.y, end.x - start.x))
        context.scaleBy(x: width / natural, y: height / (font.ascent + font.descent))
        context.setTextDrawingMode(.invisible)
        letters.drawLine(x: 0, y: font.descent, context)
        context.restoreGState()
    }

    private func draw(_ data: Data, in area: PDFArea) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        context.draw(image, in: area.rect)
    }
}
#endif
