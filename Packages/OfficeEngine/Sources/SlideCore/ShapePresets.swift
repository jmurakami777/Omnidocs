/// The shapes with a name, in a short form of the language that Office uses for them: numbers that the user can
/// move, formulas, outlines, and the place for text. Steps: M move, L lines, C and Q curves, A arc, Z close.
enum ShapePresets {
    struct Shape: Sendable {
        let numbers: [(name: String, value: Int)]
        let formulas: [(name: String, formula: String)]
        let paths: [Substring]
        let text: [Substring]
    }

    /// For the choice of a new shape.
    static let forNew = [
        "rect", "roundRect", "ellipse", "triangle", "rtTriangle", "diamond", "parallelogram", "trapezoid", "pentagon",
        "hexagon", "octagon", "plus", "star5", "heart", "rightArrow", "leftArrow", "upArrow", "downArrow",
        "leftRightArrow", "homePlate", "chevron", "wedgeRectCallout", "wedgeRoundRectCallout", "wedgeEllipseCallout",
        "donut", "can", "cube", "frame", "leftBrace", "rightBrace",
    ]

    private static let same = [
        "flowChartProcess": "rect", "flowChartDecision": "diamond", "flowChartConnector": "ellipse",
        "flowChartExtract": "triangle", "flowChartPreparation": "hexagon", "straightConnector1": "line",
        "bentConnector2": "corner2", "actionButtonBlank": "rect", "round2Rect": "round2SameRect",
        "flowChartAlternateProcess": "roundRect",
    ]

    static func shape(_ name: String) -> Shape? { shapes[same[name] ?? name] }

    private static let shapes: [String: Shape] = {
        var shapes: [String: Shape] = [:]
        for text in ShapeTexts.all {
            // name | numbers | formulas | outlines | text
            let parts = text.split(separator: "|", omittingEmptySubsequences: false)
            guard parts.count == 5 else { continue }
            let numbers = parts[1].split(separator: " "), formulas = parts[2].split(separator: ";")
            shapes[trimmed(parts[0])] = Shape(
                numbers: stride(from: 0, to: numbers.count - 1, by: 2).map {
                    (String(numbers[$0]), Int(numbers[$0 + 1]) ?? 0)
                },
                formulas: formulas.compactMap { formula in
                    let words = formula.split(separator: " ", maxSplits: 1)
                    return words.count == 2 ? (String(words[0]), String(words[1])) : nil
                },
                paths: parts[3].split(separator: "/"), text: parts[4].split(separator: " ")
            )
        }
        return shapes
    }()

    private static func trimmed(_ text: Substring) -> String { String(text.filter { $0 != " " && $0 != "\n" }) }
}
