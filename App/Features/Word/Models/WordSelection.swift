import Foundation

/// What the buttons show about the selected text. A value that differs inside of the selection is nil.
struct WordSelection: Equatable, Sendable {
    struct Table: Equatable, Sendable, Decodable {
        /// The selected cells.
        var canMerge = false
        /// With the next cell, or with the one below.
        var canMergeRight = false
        var canMergeDown = false
        var canSplit = false
    }

    struct Picture: Equatable, Sendable, Decodable {
        var width: Double?
        var height: Double?
        /// For people who cannot see it.
        var label = ""
    }

    enum List: String, Equatable, Sendable, Decodable { case bullet, number }

    var isBold = false
    var isItalic = false
    var isUnderlined = false
    var isStruck = false
    /// "superscript" or "subscript".
    var position: String?
    var font: String?
    var size: Double?
    var color: String?
    var highlight: String?
    /// The number of the style in the file.
    var style: String?
    var alignment: String?
    var lineHeight: Double?
    var before: Double?
    var after: Double?
    var list: List?
    /// The address of the link at this place.
    var link: String?
    var comments: [Int] = []
    /// Nil outside of a table.
    var table: Table?
    /// Nil when no picture is selected.
    var picture: Picture?
    /// Whether it is more than a cursor.
    var isRange = false
    /// Whether there are words here that a comment can be about.
    var canComment = false
    var canUndo = false
    var canRedo = false
}

extension WordSelection: Decodable {
    private enum CodingKeys: String, CodingKey {
        case bold, italic, underline, strike, position, font, size, color, highlight, style, align, line, before, after
        case list, link, comments, table, picture, selected, comment, undo, redo
    }

    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func flag(_ key: CodingKeys) throws -> Bool { try values.decodeIfPresent(Bool.self, forKey: key) ?? false }
        func text(_ key: CodingKeys) throws -> String? { try values.decodeIfPresent(String.self, forKey: key) }
        func number(_ key: CodingKeys) throws -> Double? { try values.decodeIfPresent(Double.self, forKey: key) }
        (isBold, isItalic) = (try flag(.bold), try flag(.italic))
        (isUnderlined, isStruck) = (try flag(.underline), try flag(.strike))
        (position, font, size) = (try text(.position), try text(.font), try number(.size))
        (color, highlight) = (try text(.color), try text(.highlight))
        (style, alignment, lineHeight) = (try text(.style), try text(.align), try number(.line))
        (before, after) = (try number(.before), try number(.after))
        list = try values.decodeIfPresent(List.self, forKey: .list)
        link = try text(.link)
        comments = try values.decodeIfPresent([Int].self, forKey: .comments) ?? []
        table = try values.decodeIfPresent(Table.self, forKey: .table)
        picture = try values.decodeIfPresent(Picture.self, forKey: .picture)
        canComment = try flag(.comment)
        (isRange, canUndo, canRedo) = (try flag(.selected), try flag(.undo), try flag(.redo))
    }
}
