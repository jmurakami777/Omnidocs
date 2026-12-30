import SlideCore
import UIKit

/// Outlines, fills and lines.
extension SlidePainter {
    func paintShape(_ item: SlideItem, in context: CGContext, picture: SlideFill.Picture? = nil) {
        let area = CGRect(origin: .zero, size: item.frame.size)
        let outlines = item.paths.map { ($0, CGPath.slide($0)) }
        if let shadow = item.shadow, item.fill != .none || picture != nil || item.line != nil {
            // The shadow belongs to everything together.
            let matrix = context.ctm, scale = hypot(matrix.a, matrix.b)
            let turn = CGFloat(-item.frame.rotation * .pi / 180)
            let cosine: CGFloat = cos(turn), sine: CGFloat = sin(turn)
            let across = shadow.offset.width * cosine - shadow.offset.height * sine
            let down = shadow.offset.width * sine + shadow.offset.height * cosine
            let step = CGSize(width: across, height: down).applying(matrix)
            context.setShadow(offset: step, blur: shadow.blur * scale, color: UIColor(shadow.color).cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
        }
        for (path, outline) in outlines where path.shade != .none {
            context.saveGState()
            context.addPath(outline)
            context.clip()
            paint(item.fill, area: area, in: context)
            if let picture { paint(picture, area: area, in: context, tellsProblem: true) }
            if let shade = path.shade.color {
                context.setFillColor(shade.cgColor)
                context.fill(area.insetBy(dx: -area.width, dy: -area.height))
            }
            context.restoreGState()
        }
        if let line = item.line {
            for (path, outline) in outlines where path.hasLine { stroke(line, path, outline, in: context) }
        }
        if item.shadow != nil, item.fill != .none || picture != nil || item.line != nil {
            context.endTransparencyLayer()
        }
    }

    // MARK: Fills

    /// The context is clipped to the shape already.
    func paint(_ fill: SlideFill, area: CGRect, in context: CGContext) {
        switch fill {
        case .none: break
        case .color(let color):
            context.setFillColor(UIColor(color).cgColor)
            // Outlines can go beyond the frame.
            context.fill(context.boundingBoxOfClipPath)
        case .gradient(let gradient): paint(gradient, area, in: context)
        case .picture(let picture): paint(picture, area: area, in: context)
        }
    }

    private func paint(_ gradient: SlideFill.Gradient, _ area: CGRect, in context: CGContext) {
        let colors = gradient.stops.map { UIColor($0.color).cgColor }, places = gradient.stops.map { CGFloat($0.place) }
        guard let paint = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: places
        ) else { return }
        let options: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        guard let degrees = gradient.angle else {
            let center = CGPoint(
                x: area.minX + gradient.center.x * area.width, y: area.minY + gradient.center.y * area.height
            )
            let reach = hypot(
                max(center.x - area.minX, area.maxX - center.x), max(center.y - area.minY, area.maxY - center.y)
            )
            context.drawRadialGradient(
                paint, startCenter: center, startRadius: 0, endCenter: center, endRadius: reach, options: options
            )
            return
        }
        let angle = CGFloat(degrees * .pi / 180), across: CGFloat = cos(angle), down: CGFloat = sin(angle)
        let reach = (abs(area.width * across) + abs(area.height * down)) / 2
        context.drawLinearGradient(
            paint, start: CGPoint(x: area.midX - across * reach, y: area.midY - down * reach),
            end: CGPoint(x: area.midX + across * reach, y: area.midY + down * reach), options: options
        )
    }

    func paint(_ picture: SlideFill.Picture, area: CGRect, in context: CGContext, tellsProblem: Bool = false) {
        guard let image = pictures.image(picture.part, of: deck) else {
            if tellsProblem { paintNotice("Picture", area, in: context) }
            return
        }
        context.saveGState()
        defer { context.restoreGState() }
        context.setAlpha(picture.opacity)
        context.interpolationQuality = .high
        let own = CGSize(width: image.width, height: image.height)
        if let tile = picture.tile {
            // Pixels count as at 96 for each inch.
            let size = CGSize(width: own.width * 0.75 * tile.width, height: own.height * 0.75 * tile.height)
            return paint(image, tiles: size, area, in: context)
        }
        let target = CGRect(
            x: area.minX + area.width * picture.inset.left, y: area.minY + area.height * picture.inset.top,
            width: area.width * (1 - picture.inset.left - picture.inset.right),
            height: area.height * (1 - picture.inset.top - picture.inset.bottom)
        )
        let crop = picture.crop, (wide, high) = (1 - crop.left - crop.right, 1 - crop.top - crop.bottom)
        guard wide > 0, high > 0 else { return }
        // The whole picture is painted so large that its middle part fills the frame.
        let size = CGSize(width: target.width / wide, height: target.height / high)
        context.clip(to: target)
        paint(image, CGRect(
            x: target.minX - crop.left * size.width, y: target.minY - crop.top * size.height,
            width: size.width, height: size.height
        ), in: context)
    }

    private func paint(_ image: CGImage, tiles size: CGSize, _ area: CGRect, in context: CGContext) {
        guard size.width > 2, size.height > 2 else { return }
        for y in stride(from: area.minY, to: area.maxY, by: size.height) {
            for x in stride(from: area.minX, to: area.maxX, by: size.width) {
                paint(image, CGRect(x: x, y: y, width: size.width, height: size.height), in: context)
            }
        }
    }

    /// Pictures count from below.
    private func paint(_ image: CGImage, _ area: CGRect, in context: CGContext) {
        context.saveGState()
        context.translateBy(x: area.minX, y: area.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: area.size))
        context.restoreGState()
    }

    // MARK: Lines

    func stroke(_ line: SlideLine, _ path: SlidePath, _ outline: CGPath, in context: CGContext) {
        guard line.width > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let color = UIColor(line.color).cgColor
        context.setStrokeColor(color)
        context.setFillColor(color)
        context.setLineWidth(line.width)
        context.setLineCap(line.cap == .rnd ? .round : line.cap == .sq ? .square : .butt)
        context.setLineJoin(.round)
        let dashes = line.dash.lengths.map { CGFloat($0 * max(line.width, 0.75)) }
        if !dashes.isEmpty { context.setLineDash(phase: 0, lengths: dashes) }
        let ends = path.ends
        var shown = outline
        // A thick line must not look out of the point of its arrow.
        if case .line = path.steps.last, path.steps.count == 2, let ends {
            let from = line.start.map { $0.cut(ends.start, line.width) } ?? ends.start.point
            let to = line.end.map { $0.cut(ends.end, line.width) } ?? ends.end.point
            let short = CGMutablePath()
            short.move(to: from)
            short.addLine(to: to)
            shown = short
        }
        context.addPath(shown)
        context.strokePath()
        guard let ends else { return }
        context.setLineDash(phase: 0, lengths: [])
        line.start?.paint(ends.start, line.width, in: context)
        line.end?.paint(ends.end, line.width, in: context)
    }
}

extension CGPath {
    static func slide(_ path: SlidePath) -> CGPath {
        let new = CGMutablePath()
        for step in path.steps {
            switch step {
            case .move(let point): new.move(to: point)
            case .line(let point): if new.isEmpty { new.move(to: point) } else { new.addLine(to: point) }
            case .curve(let first, let second, let end):
                if new.isEmpty { new.move(to: first) }
                new.addCurve(to: end, control1: first, control2: second)
            case .close: if !new.isEmpty { new.closeSubpath() }
            }
        }
        return new
    }
}

/// The end of a line, and where it points to.
struct SlideLineEnd {
    let point: CGPoint
    /// Has the length 1.
    let direction: CGVector

    init?(_ point: CGPoint, from other: CGPoint) {
        let (x, y) = (point.x - other.x, point.y - other.y), length = hypot(x, y)
        guard length > 0 else { return nil }
        self.point = point
        direction = CGVector(dx: x / length, dy: y / length)
    }
}

extension SlidePath {
    /// Nil for closed outlines.
    fileprivate var ends: (start: SlideLineEnd, end: SlideLineEnd)? {
        guard !steps.contains(.close), steps.count > 1, case .move(let first) = steps[0] else { return nil }
        var points = [first]
        for step in steps.dropFirst() {
            switch step {
            case .move(let point), .line(let point): points.append(point)
            case .curve(let one, let two, let end): points += [one, two, end]
            case .close: break
            }
        }
        // Points at the same place say nothing about the direction.
        guard let last = points.last, let next = points.first(where: { $0 != first }),
            let before = points.last(where: { $0 != last }), let start = SlideLineEnd(first, from: next),
            let end = SlideLineEnd(last, from: before) else { return nil }
        return (start, end)
    }
}

extension SlidePath.Shade {
    fileprivate var color: UIColor? {
        switch self {
        case .norm, .none: nil
        case .lighten: UIColor(white: 1, alpha: 0.4)
        case .lightenLess: UIColor(white: 1, alpha: 0.2)
        case .darken: UIColor(white: 0, alpha: 0.4)
        case .darkenLess: UIColor(white: 0, alpha: 0.2)
        }
    }
}

extension SlideLine.Dash {
    /// In widths of the line.
    fileprivate var lengths: [Double] {
        switch self {
        case .solid: []
        case .dot: [1, 3]
        case .dash: [4, 3]
        case .lgDash: [8, 3]
        case .dashDot: [4, 3, 1, 3]
        case .lgDashDot: [8, 3, 1, 3]
        case .lgDashDotDot: [8, 3, 1, 3, 1, 3]
        case .sysDot: [1, 1]
        case .sysDash: [3, 1]
        case .sysDashDot: [3, 1, 1, 1]
        case .sysDashDotDot: [3, 1, 1, 1, 1, 1]
        }
    }
}

extension SlideLine.Head {
    /// Thin lines would have heads that nobody sees.
    private func size(_ line: Double) -> (length: Double, width: Double) {
        (length * max(line, 2), width * max(line, 2))
    }

    /// Where the line itself has to stop.
    fileprivate func cut(_ end: SlideLineEnd, _ line: Double) -> CGPoint {
        guard kind == .triangle || kind == .stealth else { return end.point }
        let back = size(line).length * 0.6
        return CGPoint(x: end.point.x - end.direction.dx * back, y: end.point.y - end.direction.dy * back)
    }

    fileprivate func paint(_ end: SlideLineEnd, _ line: Double, in context: CGContext) {
        let (length, width) = size(line)
        context.saveGState()
        defer { context.restoreGState() }
        // The tip is at the beginning, and the head goes to the left.
        context.translateBy(x: end.point.x, y: end.point.y)
        context.rotate(by: atan2(end.direction.dy, end.direction.dx))
        func points(_ places: [(Double, Double)]) {
            context.addLines(between: places.map { CGPoint(x: $0.0 * length, y: $0.1 * width / 2) })
        }
        switch kind {
        case .triangle: points([(0, 0), (-1, -1), (-1, 1)])
        case .stealth: points([(0, 0), (-1, -1), (-0.65, 0), (-1, 1)])
        case .diamond: points([(0.5, 0), (0, -1), (-0.5, 0), (0, 1)])
        case .oval: context.addEllipse(in: CGRect(x: -length / 2, y: -width / 2, width: length, height: width))
        case .arrow:
            context.setLineWidth(max(line, 1))
            points([(-1, -1), (0, 0), (-1, 1)])
            context.strokePath()
            return
        }
        context.closePath()
        context.fillPath()
    }
}
