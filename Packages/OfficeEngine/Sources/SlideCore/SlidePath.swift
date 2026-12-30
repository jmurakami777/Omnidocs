#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation

/// One outline of a shape, in points from its upper left corner.
public struct SlidePath: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case move(CGPoint)
        case line(CGPoint)
        case curve(CGPoint, CGPoint, to: CGPoint)
        case close
    }

    /// Some sides of a cube are lighter or darker than its front.
    public enum Shade: String, Hashable, Sendable { case norm, none, lighten, lightenLess, darken, darkenLess }

    public internal(set) var steps: [Step] = []
    public internal(set) var shade = Shade.norm
    public internal(set) var hasLine = true
}

/// Writes a path in the language of Office, with its own way to describe parts of ellipses.
struct PathPen {
    private(set) var path = SlidePath()
    private var place = CGPoint.zero
    private var start = CGPoint.zero
    /// From the numbers of the file to points.
    let scale: CGSize

    init(scale: CGSize, shade: SlidePath.Shade = .norm, hasLine: Bool = true) {
        self.scale = scale
        path.shade = shade
        path.hasLine = hasLine
    }

    private func scaled(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * scale.width, y: point.y * scale.height)
    }

    mutating func move(_ point: CGPoint) {
        path.steps.append(.move(scaled(point)))
        (place, start) = (point, point)
    }

    mutating func line(_ point: CGPoint) {
        path.steps.append(.line(scaled(point)))
        place = point
    }

    mutating func curve(_ first: CGPoint, _ second: CGPoint, to end: CGPoint) {
        path.steps.append(.curve(scaled(first), scaled(second), to: scaled(end)))
        place = end
    }

    mutating func curve(_ middle: CGPoint, to end: CGPoint) {
        func between(_ from: CGPoint) -> CGPoint {
            CGPoint(x: from.x + (middle.x - from.x) * 2 / 3, y: from.y + (middle.y - from.y) * 2 / 3)
        }
        curve(between(place), between(end), to: end)
    }

    mutating func close() {
        path.steps.append(.close)
        place = start
    }

    /// Goes on along an ellipse. The place of the pen lies on it at the first angle.
    /// - Parameters: angles in 60,000ths of a degree, clockwise.
    mutating func arc(width: Double, height: Double, from first: Double, by sweep: Double) {
        guard width != 0 || height != 0, sweep != 0 else { return }
        guard [width, height, first, sweep].allSatisfy(\.isFinite) else { return }
        // Once around is enough.
        let sweep = min(max(sweep, -21_600_000), 21_600_000)
        let begin = Self.parameter(first, width, height)
        var length = Self.parameter(first + sweep, width, height) - begin
        // The same direction and as many turns as wanted.
        let wanted = sweep / 60_000 * .pi / 180
        length += ((wanted - length) / (2 * .pi)).rounded() * 2 * .pi
        let center = CGPoint(x: place.x - width * cos(begin), y: place.y - height * sin(begin))
        let parts = max(Int((abs(length) / (.pi / 2) - 1e-6).rounded(.up)), 1), step = length / Double(parts)
        let reach = 4 / 3 * tan(step / 4)
        for part in 0..<parts {
            let (from, to) = (begin + Double(part) * step, begin + Double(part + 1) * step)
            func point(_ angle: Double, _ pull: Double) -> CGPoint {
                CGPoint(
                    x: center.x + width * (cos(angle) - pull * sin(angle)),
                    y: center.y + height * (sin(angle) + pull * cos(angle))
                )
            }
            curve(point(from, reach), point(to, -reach), to: point(to, 0))
        }
    }

    /// The angle that the eye sees, and the one that belongs to the formula of an ellipse, are not the same.
    private static func parameter(_ angle: Double, _ width: Double, _ height: Double) -> Double {
        let angle = angle / 60_000 * .pi / 180
        let turns = (angle / (2 * .pi)).rounded(.down) * 2 * .pi
        let found = atan2(width * sin(angle), height * cos(angle))
        return turns + (found < 0 ? found + 2 * .pi : found)
    }
}
