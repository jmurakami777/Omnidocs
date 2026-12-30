import Foundation
import Observation
import SlideCore

/// A slideshow. The device and a large screen show the same one.
@MainActor
@Observable
final class PresenterModel {
    enum Tool: Equatable { case none, laser, pen }

    /// A line that the speaker has drawn. Places are parts of the width and height.
    struct Stroke: Equatable, Sendable {
        let color: UInt32
        var points: [CGPoint]
    }

    let deck: Deck
    /// Without hidden slides.
    let slides: [Int]
    /// When the slideshow began.
    let start: Date
    private(set) var index: Int
    var tool = Tool.none
    var color: UInt32 = 0xE03131
    /// Where the red point is.
    var laser: CGPoint?
    /// Nothing to see for a moment, so that everybody looks at the speaker.
    var isBlack = false
    /// The speaker sees notes and the next slide.
    var showsNotes: Bool
    /// They are never written into the file.
    private(set) var strokes: [Int: [Stroke]] = [:]
    /// The deck reads from it, so it has to stay.
    @ObservationIgnored private let copy: TemporaryCopy?

    /// - Parameter slide: where it begins.
    init(_ deck: Deck, slide: Int, copy: TemporaryCopy? = nil, showsNotes: Bool = false, start: Date = .now) {
        self.deck = deck
        self.copy = copy
        self.start = start
        self.showsNotes = showsNotes
        var shown = deck.slides.filter { !$0.isHidden }.map(\.id)
        // When everything is hidden, the user still wants to see something.
        if shown.isEmpty { shown = deck.slides.map(\.id) }
        let all = shown
        slides = all
        // From a hidden slide it goes on with the next one.
        let place = deck.index(of: slide) ?? 0
        let next = deck.slides[place...].first { all.contains($0.id) }?.id
        index = next.flatMap { all.firstIndex(of: $0) } ?? 0
    }

    var slide: Int { slides[index] }
    var next: Int? { slides.indices.contains(index + 1) ? slides[index + 1] : nil }
    var isLast: Bool { index == slides.count - 1 }
    var notes: String { deck.notes(of: slide) }
    var drawn: [Stroke] { strokes[slide] ?? [] }

    /// - Returns: false at the end.
    @discardableResult
    func goOn(by step: Int = 1) -> Bool {
        if isBlack {
            isBlack = false
            return true
        }
        guard slides.indices.contains(index + step) else { return false }
        index += step
        laser = nil
        return true
    }

    func go(to slide: Int) {
        guard let place = slides.firstIndex(of: slide) else { return }
        (index, laser, isBlack) = (place, nil, false)
    }

    // MARK: Drawing

    /// - Parameter point: a part of the width and height of the slide.
    func draw(_ point: CGPoint, isNew: Bool) {
        var all = drawn
        if isNew || all.isEmpty { all.append(Stroke(color: color, points: [])) }
        all[all.count - 1].points.append(point)
        strokes[slide] = all
    }

    func undoStroke() { _ = strokes[slide]?.popLast() }
    func erase() { strokes[slide] = nil }

    /// "4:07", or "1:02:33".
    func time(at now: Date) -> String {
        let seconds = max(Int(now.timeIntervalSince(start)), 0), minutes = seconds / 60 % 60, hours = seconds / 3_600
        func two(_ number: Int) -> String { (number < 10 ? "0" : "") + String(number) }
        let end = two(seconds % 60)
        return hours > 0 ? "\(hours):\(two(minutes)):\(end)" : "\(minutes):\(end)"
    }
}
