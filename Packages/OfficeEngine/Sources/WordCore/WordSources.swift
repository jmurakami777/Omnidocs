import OOXMLCore

/// The original elements that the content refers to by number.
struct WordSources: Sendable {
    /// Something without a width inside a paragraph, such as the beginning of a bookmark.
    struct Anchor: Equatable, Sendable {
        /// How many units of the paragraph come before it.
        let offset: Int
        let element: XMLElement
    }

    /// Where comments begin and end. A comment can reach over many paragraphs.
    struct Comments: Equatable, Sendable {
        var starts: [Int] = []
        var ends: [Int] = []
        /// All that touch this block, with those that begin before it and end after it.
        var all: [Int] = []

        mutating func add(_ other: Comments) {
            starts += other.starts
            ends += other.ends
            all += other.all.filter { !all.contains($0) }
        }
    }

    /// A paragraph, a table, a row, a cell, or something around them.
    struct Block: Sendable {
        let element: XMLElement
        /// What stands between the block in front of it and this one, and has no width.
        var leading: [XMLElement] = []
        var anchors: [Anchor] = []
        /// Of a paragraph: what is in it. The anchors count its units.
        var words: [WordInline] = []
        var units: [WordUnit] { words.flatMap(\.units) }
        var comments = Comments()
        /// How it looks beside what the editor can change.
        var css: String?
        /// Of a row or a cell: the content controls around it.
        var around: [TablePart.Wrapper] = []
        /// Of a row: its cells without what is in them.
        var cells: [WordCell]?
        /// The numbers of all blocks inside of this one.
        var inside: Range<Int>
        /// The numbers of all pictures and other things inside.
        var things: Range<Int>
    }

    var blocks: [Block] = []
    /// What stands behind the last block of the body.
    var trailing: [XMLElement] = []
    /// The page setups of all sections but the last one, and the blocks at whose end they stand.
    var setups: [(block: Int, element: XMLElement)] = []
    /// Properties of text that say more than the editor can show.
    private(set) var looks: [XMLElement] = []
    private var numbers: [XMLElement: Int] = [:]
    /// Things inside a paragraph that are only shown, and pictures.
    private(set) var inlines: [[XMLElement]] = []
    /// `w:hyperlink` without what is inside.
    private(set) var links: [XMLElement] = []

    mutating func add(_ block: XMLElement) -> Int {
        let number = blocks.count
        blocks.append(Block(
            element: block, inside: number + 1..<number + 1, things: inlines.count..<inlines.count
        ))
        return number
    }

    /// Everything that was added after a block belongs to it.
    mutating func close(_ block: Int) {
        blocks[block].inside = block + 1..<blocks.count
        blocks[block].things = blocks[block].things.lowerBound..<inlines.count
    }

    mutating func add(look: XMLElement) -> Int {
        if let known = numbers[look] { return known }
        looks.append(look)
        numbers[look] = looks.count - 1
        return looks.count - 1
    }

    mutating func add(inline: [XMLElement]) -> Int {
        inlines.append(inline)
        return inlines.count - 1
    }

    mutating func add(link: XMLElement) -> Int {
        links.append(XMLElement(link.name, link.attributes))
        return links.count - 1
    }
}

/// The smallest thing that can stand between two places inside a paragraph.
enum WordUnit: Equatable, Sendable {
    case letter(Unicode.Scalar)
    case pause(WordBreak)
    /// A picture, or something that is only shown.
    case thing(Int?)
    /// Between two paragraphs that were one before.
    case newParagraph
}

extension WordInline {
    var units: [WordUnit] {
        switch self {
        case .text(let text, _): text.unicodeScalars.map(WordUnit.letter)
        case .pause(let kind, _): [.pause(kind)]
        case .picture(let picture, _): [.thing(picture.source)]
        case .kept(let kept, _): [.thing(kept.source)]
        }
    }
}
