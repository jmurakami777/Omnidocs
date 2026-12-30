import Foundation
import OOXMLCore

/// A remark beside the text.
public struct WordComment: Equatable, Identifiable, Sendable {
    public let id: Int
    public var author: String
    public var date: Date?
    public var text: String

    public init(id: Int, author: String, date: Date?, text: String) {
        self.id = id
        self.author = author
        self.date = date
        self.text = text
    }
}

extension WordComment {
    static let type = "application/vnd.openxmlformats-officedocument.wordprocessingml.comments+xml"

    private static let format = Date.ISO8601FormatStyle(timeZone: .gmt)

    /// Word writes the time that the clock on the wall shows, but calls it Greenwich time.
    static func read(_ text: String, in zone: TimeZone = .current) -> Date? {
        guard let time = try? format.parse(text.hasSuffix("Z") ? text : text + "Z") else { return nil }
        return time.addingTimeInterval(-Double(zone.secondsFromGMT(for: time)))
    }

    static func written(_ date: Date, in zone: TimeZone = .current) -> String {
        format.format(date.addingTimeInterval(Double(zone.secondsFromGMT(for: date))))
    }

    init?(_ element: XMLElement) {
        guard let id = element.whole("w:id") else { return nil }
        self.init(
            id: id, author: element["w:author"] ?? "",
            date: element["w:date"].flatMap { Self.read($0) },
            text: element.all("w:p").map { $0.visibleText.trimmingCharacters(in: .whitespaces) }
                .joined(separator: "\n")
        )
    }

    /// - Parameter styles: whether the file has the usual styles for comments.
    func element(styles: WordStyles) -> XMLElement {
        let letters = author.split(separator: " ").compactMap(\.first).prefix(3)
        let paragraphs = text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().map { index, line in
            var children: [XMLElement] = []
            if let style = styles.named("annotation text") {
                children.append(XMLElement("w:pPr", [:], [XMLElement("w:pStyle", ["w:val": style.id])]))
            }
            if index == 0 { children.append(Self.mark("w:annotationRef", styles: styles)) }
            let words = XMLElement("w:t", [XMLAttribute("xml:space", "preserve")], [.text(String(line))])
            return XMLElement("w:p", [:], children + [XMLElement("w:r", [:], [words])])
        }
        return XMLElement("w:comment", [
            "w:id": String(id), "w:author": author, "w:date": date.map { Self.written($0) },
            "w:initials": String(letters),
        ], paragraphs)
    }

    /// The run that connects a comment with its place.
    static func mark(_ name: String, id: Int? = nil, styles: WordStyles) -> XMLElement {
        let style = styles.named("annotation reference", kind: "character").map {
            XMLElement("w:rPr", [:], [XMLElement("w:rStyle", ["w:val": $0.id])])
        }
        return XMLElement("w:r", [:], [style].compactMap(\.self) + [XMLElement(name, ["w:id": id.map(String.init)])])
    }

    /// Changes the list of comments. Those that are the same stay as they are.
    static func changing(
        _ xml: XMLElement?, to comments: [WordComment], styles: WordStyles, isStrict: Bool
    ) -> XMLElement {
        var root = xml ?? WordTemplates.root("w:comments", isStrict: isStrict)
        let old = Dictionary(root.all("w:comment").compactMap { element in
            WordComment(element).map { ($0.id, (comment: $0, element: element)) }
        }) { first, _ in first }
        root.children = comments.map { comment in
            if let known = old[comment.id], known.comment == comment { return .element(known.element) }
            return .element(comment.element(styles: styles).takingNumbers(of: old[comment.id]?.element))
        }
        return root
    }
}

extension XMLElement {
    /// Whether a comment is an answer, or is done, stands in another part, which knows the last paragraph by number.
    fileprivate func takingNumbers(of old: XMLElement?) -> XMLElement {
        guard let old, let paragraph = old.all("w:p").last,
              let place = children.lastIndex(where: { if case .element = $0 { true } else { false } }),
              case .element(var last) = children[place] else { return self }
        last.attributes = paragraph.attributes
        var copy = self
        copy.children[place] = .element(last)
        copy["w:initials"] = old["w:initials"]
        return copy
    }
}
