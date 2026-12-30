import Foundation
import OOXMLCore

/// A Word file, taken apart for the editor. It never changes: every save starts again from the file as it was
/// opened, so nothing can get lost on the way from one save to the next.
public struct WordFile: Sendable {
    let package: OfficePackage
    let styles: WordStyles
    let numbering: WordNumbering
    let body: WordStory
    /// By the number of the header or footer.
    let stories: [Int: WordStory]
    public let margins: [WordMargin]
    public let sections: [WordSection]
    public let comments: [WordComment]
    /// Word writes down who has changed what in this file. OmniDocs does not.
    public let recordsChanges: Bool
    /// The headers and footers of pages with even numbers are different.
    public let hasEvenPages: Bool
    /// The few files in the strict format have other names for the same things.
    let isStrict: Bool

    /// An empty file.
    public init() throws(OfficeError) { try self.init(WordTemplates.document()) }

    /// - Parameter file: must stay where it is as long as this value is used.
    public init(_ file: URL) throws(OfficeError) { try self.init(OfficePackage(file)) }

    init(_ package: OfficePackage) throws(OfficeError) {
        self.package = package
        let main = try package.mainPart().name
        guard let root = try package.xml(of: main), root.name == "w:document" else { throw .otherFormat }
        let relationships = try package.relationships(of: main)
        func part(_ kind: String) throws(OfficeError) -> XMLElement? {
            guard let part = relationships.first(kind)?.part else { return nil }
            return try package.xml(of: part)
        }
        isStrict = root["xmlns:w"] == WordTemplates.root("w:p", isStrict: true)["xmlns:w"]
        styles = WordStyles(try part("styles"), theme: try part("theme"))
        numbering = WordNumbering(try part("numbering"), isStrict: isStrict)
        comments = try part("comments")?.all("w:comment").compactMap(WordComment.init) ?? []
        let settings = try part("settings")
        recordsChanges = settings?.flag("w:trackRevisions", attribute: "w:val") == true
        hasEvenPages = settings?.flag("w:evenAndOddHeaders", attribute: "w:val") == true
        body = WordStory(
            part: main, root: root, relationships: relationships, styles: styles, comments: Set(comments.map(\.id))
        )
        var pages = MarginReader(package: package, relationships: relationships, styles: styles)
        for setup in Self.setups(in: root) { try pages.add(setup) }
        pages.addMissing()
        (sections, margins, stories) = (pages.sections, pages.margins, pages.stories)
    }

    /// The page setup of each section, from top to bottom. That of the last one belongs to the body.
    private static func setups(in root: XMLElement) -> [XMLElement?] {
        guard let body = root.first("w:body") else { return [nil] }
        return setups(inside: body) + [body.first("w:sectPr")]
    }

    private static func setups(inside parent: XMLElement) -> [XMLElement] {
        parent.elements.flatMap { element -> [XMLElement] in
            switch element.name {
            case "w:p": element.at("w:pPr", "w:sectPr").map { [$0] } ?? []
            case "w:sdt": element.first("w:sdtContent").map(setups) ?? []
            default: []
            }
        }
    }

    // MARK: Pictures

    /// A picture of the file.
    public func media(_ name: String) -> (data: Data, type: String)? {
        let part = PartName(name)
        guard let type = package.type(of: part), type.hasPrefix("image/"),
              let data = try? package.data(of: part) else { return nil }
        return (data, type)
    }
}

/// Collects the headers and footers of all sections.
private struct MarginReader {
    let package: OfficePackage
    let relationships: Relationships
    let styles: WordStyles
    private(set) var sections: [WordSection] = []
    private(set) var margins: [WordMargin] = []
    private(set) var stories: [Int: WordStory] = [:]
    private var numbers: [PartName: Int] = [:]

    init(package: OfficePackage, relationships: Relationships, styles: WordStyles) {
        self.package = package
        self.relationships = relationships
        self.styles = styles
    }

    mutating func add(_ setup: XMLElement?) throws(OfficeError) {
        var section = WordSection(setup)
        // What a section does not say is the same as in the section in front of it.
        section.margins = sections.last?.margins ?? [:]
        for reference in setup?.elements ?? [] {
            guard let place = WordMargin.Place(rawValue: String(reference.name.dropFirst(2).dropLast(9))),
                  reference.name.hasSuffix("Reference"), let id = reference["r:id"],
                  let part = relationships[id]?.part else { continue }
            let kind = WordMargin.Kind(place, reference["w:type"].flatMap(WordMargin.Pages.init) ?? .all)
            section.margins[kind] = try number(of: part, kind)
        }
        sections.append(section)
    }

    private mutating func number(of part: PartName, _ kind: WordMargin.Kind) throws(OfficeError) -> Int? {
        if let known = numbers[part] { return known }
        guard let root = try package.xml(of: part) else { return nil }
        let id = margins.count
        stories[id] = WordStory(
            part: part, root: root, relationships: try package.relationships(of: part), styles: styles
        )
        margins.append(WordMargin(
            id: id, kind: kind, section: sections.count, text: root.visibleText.trimmingCharacters(in: .whitespaces)
        ))
        numbers[part] = id
        return id
    }

    /// Room for a header and a footer that do not exist yet.
    mutating func addMissing() {
        for place in [WordMargin.Place.header, .footer] {
            let kind = WordMargin.Kind(place, .all)
            guard sections[0].margins[kind] == nil else { continue }
            let id = margins.count
            margins.append(WordMargin(id: id, kind: kind, section: 0, text: ""))
            for index in sections.indices {
                guard sections[index].margins[kind] == nil else { break }
                sections[index].margins[kind] = id
            }
        }
    }
}
