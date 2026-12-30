#if canImport(UIKit)
import CoreText
import PDFCore
import UIKit

/// The fields of a form, as Acrobat draws them.
extension PDFBrush {
    private static let smallestLetters = 4.0, usualLetters = 12.0
    private static let chosenLine = PDFColor(red: 0.6, green: 0.76, blue: 0.86)

    func draw(_ field: PDFFieldLook) {
        let style = field.style, page = PDFArea(x: 0, y: 0, width: field.width, height: field.height)
        let isRound = if case .button(_, isRound: true) = field.content { true } else { false }
        drawBox(page, style, isRound: isRound)
        let box = stand(in: page, turn: style.turn).grown(by: -style.edge)
        guard box.width > 1, box.height > 1 else { return }
        context.clip(to: box.rect)
        switch field.content {
        case .text(let text, isMultiline: true): drawText(text, in: box.grown(x: -2, y: -1), style)
        case .text(let text, isMultiline: false):
            if let count = style.boxes, count > 0 {
                drawLetters(of: text, in: box, count: count, style)
            } else {
                drawLine(text, in: box.grown(x: -2, y: 0), style, size: style.text.size)
            }
        case .lines(let lines, let chosen): drawLines(lines, chosen: chosen, in: box, style)
        case .button(let isOn, _): if isOn { drawSymbol(style.symbol, in: box, style.text.color) }
        }
    }

    // MARK: Box

    private func drawBox(_ box: PDFArea, _ style: PDFFieldStyle, isRound: Bool) {
        if let color = style.background {
            context.setFillColor(color.cgColor)
            if isRound { context.fillEllipse(in: box.rect) } else { context.fill(box.rect) }
        }
        guard let color = style.borderColor, style.borderWidth > 0 else { return }
        let width = style.borderWidth, line = box.grown(by: -width / 2)
        context.saveGState()
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(width)
        if style.border == .dashed { context.setLineDash(phase: 0, lengths: [3, 3]) }
        if style.border == .underline {
            context.addLines(between: [CGPoint(x: box.x, y: line.y), CGPoint(x: box.right, y: line.y)])
        } else if isRound {
            context.addEllipse(in: line.rect)
        } else {
            context.addRect(line.rect)
        }
        context.strokePath()
        if !isRound, style.border == .raised || style.border == .sunken { drawShade(in: box.grown(by: -width), style) }
        context.restoreGState()
    }

    /// The light comes from the upper left corner.
    private func drawShade(in box: PDFArea, _ style: PDFFieldStyle) {
        let line = box.grown(by: -style.borderWidth / 2)
        let light = PDFColor(red: 1, green: 1, blue: 1), dark = PDFColor(red: 0.5, green: 0.5, blue: 0.5)
        let colors = style.border == .raised ? [light, dark] : [dark, light]
        let corners = [CGPoint(x: line.x, y: line.top), CGPoint(x: line.right, y: line.y)]
        for (color, corner) in zip(colors, corners) {
            context.setStrokeColor(color.cgColor)
            context.addLines(between: [
                CGPoint(x: line.x, y: line.y), corner, CGPoint(x: line.right, y: line.top),
            ])
            context.strokePath()
        }
    }

    // MARK: Text

    private func drawLine(_ text: String, in box: PDFArea, _ style: PDFFieldStyle, size: Double?) {
        let text = text.split(whereSeparator: { $0.isNewline }).joined(separator: " ")
        let font = CTFont.font(for: style.text, size: size ?? largest(text, in: box, style))
        let letters = PDFLetters(text, font: font, color: style.text.color), rest = box.width - letters.width
        let distance: Double = switch style.alignment {
        case .left: 0
        case .center: max(0, rest / 2)
        case .right: max(0, rest)
        }
        letters.drawLine(x: box.x + distance, y: box.center.y - font.drop, context)
    }

    /// The size for letters that have to fill their field.
    private func largest(_ text: String, in box: PDFArea, _ style: PDFFieldStyle) -> Double {
        let size = box.height * 0.75
        let width = PDFLetters(text, font: .font(for: style.text, size: size), color: .black).width
        return max(Self.smallestLetters, width > box.width ? size * box.width / width : size)
    }

    private func drawText(_ text: String, in box: PDFArea, _ style: PDFFieldStyle) {
        func letters(_ size: Double) -> PDFLetters {
            let font = CTFont.font(for: style.text, size: size)
            return PDFLetters(text, font: font, color: style.text.color, alignment: style.alignment)
        }
        var size = style.text.size ?? Self.usualLetters
        if style.text.size == nil {
            while size > Self.smallestLetters, letters(size).size(width: box.width).height > box.height { size -= 0.5 }
        }
        letters(size).draw(in: box, context)
    }

    /// Every letter stands in the middle of a box of its own.
    private func drawLetters(of text: String, in box: PDFArea, count: Int, _ style: PDFFieldStyle) {
        let width = box.width / Double(count)
        let size = style.text.size ?? max(Self.smallestLetters, min(box.height * 0.75, width * 1.1))
        let font = CTFont.font(for: style.text, size: size)
        for (index, letter) in text.filter({ !$0.isNewline }).prefix(count).enumerated() {
            let letters = PDFLetters(String(letter), font: font, color: style.text.color)
            let middle = box.x + (Double(index) + 0.5) * width
            letters.drawLine(x: middle - letters.width / 2, y: box.center.y - font.drop, context)
        }
    }

    private func drawLines(_ lines: [String], chosen: Set<Int>, in box: PDFArea, _ style: PDFFieldStyle) {
        let size = style.text.size ?? Self.usualLetters, height = size * 1.2
        let visible = max(1, Int(box.height / height))
        // A chosen line must not be hidden below the others.
        let first = max(0, min((chosen.min() ?? 0) - visible + 1, lines.count - 1))
        for (row, index) in lines.indices.dropFirst(first).prefix(visible + 1).enumerated() {
            let line = PDFArea(x: box.x, y: box.top - Double(row + 1) * height, width: box.width, height: height)
            if chosen.contains(index) {
                context.setFillColor(Self.chosenLine.cgColor)
                context.fill(line.rect)
            }
            drawLine(lines[index], in: line.grown(x: -2, y: 0), style, size: size)
        }
    }

    // MARK: Buttons

    private func drawSymbol(_ symbol: PDFFieldStyle.Symbol, in box: PDFArea, _ color: PDFColor) {
        let size = min(box.width, box.height), center = box.center
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: center.x + (x - 0.5) * size, y: center.y + (y - 0.5) * size)
        }
        let middle = CGRect(origin: point(0.25, 0.25), size: CGSize(width: size / 2, height: size / 2))
        context.setFillColor(color.cgColor)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(size * 0.13)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        switch symbol {
        case .check: context.addLines(between: [point(0.2, 0.5), point(0.42, 0.26), point(0.8, 0.76)])
        case .cross:
            context.addLines(between: [point(0.22, 0.22), point(0.78, 0.78)])
            context.addLines(between: [point(0.22, 0.78), point(0.78, 0.22)])
        case .circle: context.fillEllipse(in: middle)
        case .square: context.fill(middle)
        case .diamond: context.addLines(between: Self.corners(4, inner: 0.38).map { point($0.x, $0.y) })
        case .star: context.addLines(between: Self.corners(10, inner: 0.16).map { point($0.x, $0.y) })
        }
        if symbol == .check || symbol == .cross { context.strokePath() } else { context.fillPath() }
    }

    /// Around the middle of a square with the size 1. Every second corner has the distance `inner`.
    private static func corners(_ count: Int, inner: Double) -> [PDFPoint] {
        (0..<count).map { index in
            let distance = index % 2 == 1 ? inner : 0.38
            let angle = Double(index) / Double(count) * 2 * Double.pi
            return PDFPoint(x: 0.5 + distance * sin(angle), y: 0.5 + distance * cos(angle))
        }
    }
}

extension PDFFieldStyle {
    /// How much of the field its frame needs.
    fileprivate var edge: Double {
        guard borderColor != nil else { return 0 }
        return border == .raised || border == .sunken ? 2 * borderWidth : borderWidth
    }
}
#endif
