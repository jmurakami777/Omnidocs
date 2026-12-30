import Foundation

/// Why something in a workbook cannot be changed.
public enum SheetProblem: Error, Equatable, Sendable {
    case protected
    case tooManyCells
    /// Some cells belong together, and only a part of them would change.
    case partOfArray
    case tableInTheWay
    case pivotInTheWay
    case mergedCells
    case commentsInTheWay
    case formula
    /// The app shows such functions, but cannot take new ones.
    case function(String)
    case sheetName
    case sheetNameTaken
    case lastSheet
    /// The new cells would lie outside of the sheet.
    case noRoom
    case nothingToSort
    case otherFilter
    case nothingToDraw
}

extension SheetProblem: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .protected: "This sheet is protected against changes."
        case .tooManyCells: "These are too many cells at once. Choose a smaller area."
        case .partOfArray: "These cells belong to one formula. Only all of them can be changed together."
        case .tableInTheWay: "A table is in the way. Rows and columns cannot be added or removed here."
        case .pivotInTheWay: "A pivot table is in the way. OmniDocs cannot move it."
        case .mergedCells: "This does not work with merged cells. Separate them first."
        case .commentsInTheWay: "Some of these cells have comments, which would then belong to other cells."
        case .formula: "This formula is not complete, or has a mistake."
        case .function(let name): "OmniDocs cannot add formulas with \(name)."
        case .sheetName: "A sheet name has 1 to 31 letters, and none of these: \\ / ? * [ ] :"
        case .sheetNameTaken: "Another sheet already has this name."
        case .lastSheet: "A file needs at least one sheet that can be seen."
        case .noRoom: "There is no room for this at the edge of the sheet."
        case .nothingToSort: "Choose at least two rows to sort."
        case .otherFilter: "This list has a filter that OmniDocs does not know. Remove the filter first."
        case .nothingToDraw: "Choose cells with numbers for the chart."
        }
    }
}
