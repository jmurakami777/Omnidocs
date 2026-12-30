import Foundation
import OOXMLCore

/// The look of some letters.
public struct SlideRunLook: Equatable, Sendable {
    public enum Capitals: String, Hashable, Sendable { case none, all, small }

    public var font = "Calibri"
    /// For Chinese, Japanese and Korean. Empty: as iOS wants it.
    public var eastAsianFont = ""
    public var size = 18.0
    public var isBold = false
    public var isItalic = false
    public var isUnderlined = false
    public var isStruck = false
    public var color = SlideColor.black
    public var marker: SlideColor?
    /// Above 0: raised, below: lowered, as a part of the size.
    public var baseline = 0.0
    public var spacing = 0.0
    public var capitals = Capitals.none
    /// Somewhere on the internet.
    public var link: String?

    public init() {}
}

public struct SlideRun: Equatable, Sendable {
    public enum Kind: Hashable, Sendable {
        case text
        /// A new line in the same paragraph.
        case line
        /// Such as "slidenum" or "datetime1". The text is what was right when somebody saved it.
        case field(String)
    }

    public var text: String
    public var look: SlideRunLook
    public var kind = Kind.text

    public init(text: String, look: SlideRunLook, kind: Kind = .text) {
        (self.text, self.look, self.kind) = (text, look, kind)
    }
}

public struct SlideParagraph: Equatable, Sendable {
    public enum Alignment: String, Hashable, Sendable, CaseIterable {
        case left = "l", center = "ctr", right = "r", justified = "just"
    }

    public enum Spacing: Hashable, Sendable {
        /// Of the height of a line.
        case share(Double)
        case points(Double)
    }

    public struct Bullet: Equatable, Sendable {
        public let text: String
        public let look: SlideRunLook
    }

    public var runs: [SlideRun] = []
    public var alignment = Alignment.left
    /// From 0 to 8.
    public var level = 0
    /// Where the lines begin, and how much farther the first one.
    public var margin = 0.0
    public var indent = 0.0
    public var lineSpacing = Spacing.share(1)
    public var before = Spacing.points(0)
    public var after = Spacing.points(0)
    public var bullet: Bullet?
    /// For an empty paragraph.
    public var endLook = SlideRunLook()

    public init() {}

    public var text: String { runs.map { $0.kind == .line ? "\n" : $0.text }.joined() }
}

public struct SlideText: Equatable, Sendable {
    public enum Anchor: String, Hashable, Sendable, CaseIterable { case top = "t", middle = "ctr", bottom = "b" }

    public enum Fit: Hashable, Sendable {
        case none
        /// The letters are this much smaller than they say, and the lines are closer.
        case smaller(scale: Double, lines: Double)
        /// The shape grows with its text.
        case grows
    }

    public enum Direction: Hashable, Sendable { case normal, down, up }

    public var paragraphs: [SlideParagraph] = []
    public var insets = Edges(left: 7.2, top: 3.6, right: 7.2, bottom: 3.6)
    public var anchor = Anchor.top
    /// Together the lines stand in the middle, but begin at the same place.
    public var isCentered = false
    public var wraps = true
    public var fit = Fit.none
    public var direction = Direction.normal

    public init() {}

    public var isEmpty: Bool { paragraphs.allSatisfy { $0.runs.allSatisfy(\.text.isEmpty) } }
    public var text: String { paragraphs.map(\.text).joined(separator: "\n") }
}
