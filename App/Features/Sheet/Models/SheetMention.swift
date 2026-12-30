import FormulaCore
import SheetCore

/// Cells that a formula names, with a color for the text and for the frame around the cells.
struct SheetMention: Equatable, Sendable {
    /// In the text of the formula.
    let place: Range<Int>
    let range: CellRange
    /// The same cells always have the same color.
    let color: Int
    /// They are on the sheet that is shown.
    let isHere: Bool
    /// The last touch has chosen them, and the next one changes them.
    let isPointed: Bool
}

extension SheetEdit {
    /// - Parameter shown: the sheet on the screen.
    func mentions(on shown: Sheet) -> [SheetMention] {
        var colors: [CellReference: Int] = [:]
        return FormulaTyping.mentions(in: text).map { mention in
            let reference = mention.reference
            // "$A$1" and "A1" are the same cells.
            let key = CellReference(reference.range, sheet: reference.sheet?.lowercased())
            let color = colors[key] ?? colors.count
            colors[key] = color
            let isHere = reference.sheet.map { $0.lowercased() == shown.name.lowercased() } ?? (sheet == shown.id)
            return SheetMention(
                place: mention.place, range: reference.range, color: color, isHere: isHere,
                isPointed: mention.place == pointed
            )
        }
    }
}
