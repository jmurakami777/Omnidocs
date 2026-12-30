import Foundation
import OOXMLCore

/// Writes what stands inside one paragraph.
struct InlineWriter {
    /// What the writer collects for the whole part.
    struct Shared: Sendable {
        let sources: WordSources
        let styles: WordStyles
        /// New pictures, and the parts of the file where they are.
        let media: [String: PartName]
        var relationships: Relationships
        /// The highest number of a picture so far. Each one needs its own.
        var pictures: Int
        /// The few files in the strict format have other names for the same things.
        let isStrict: Bool
        /// What stands in the text already. Everything else with the same number is a copy.
        var used: Set<Int> = []
    }

    var shared: Shared
    private var elements: [XMLElement] = []
    private var link: WordLink?
    private var linked: [XMLElement] = []

    init(shared: Shared) {
        self.shared = shared
    }

    /// - Parameters:
    ///   - starts: the comments that begin in this paragraph.
    ///   - ends: the comments that end in this paragraph.
    mutating func write(
        _ inlines: [WordInline], anchors: [WordSources.Anchor], starts: Set<Int>, ends: Set<Int>
    ) -> [XMLElement] {
        var pieces = Self.split(inlines, at: anchors.map(\.offset))[...], anchors = anchors[...], offset = 0
        var waiting = starts
        while true {
            while let anchor = anchors.first, anchor.offset <= offset || pieces.isEmpty {
                put(anchor.element)
                anchors.removeFirst()
            }
            guard let piece = pieces.popFirst() else { break }
            for id in piece.style.comments where waiting.remove(id) != nil {
                put(XMLElement("w:commentRangeStart", ["w:id": String(id)]))
            }
            write(piece)
            offset += piece.units.count
            for id in piece.style.comments where ends.contains(id) && !pieces.contains(where: {
                $0.style.comments.contains(id)
            }) {
                put(XMLElement("w:commentRangeEnd", ["w:id": String(id)]))
                put(WordComment.mark("w:commentReference", id: id, styles: shared.styles))
            }
        }
        endLink()
        defer { elements = [] }
        return elements
    }

    /// Cuts texts where an anchor belongs.
    private static func split(_ inlines: [WordInline], at places: [Int]) -> [WordInline] {
        guard !places.isEmpty else { return inlines }
        let places = Set(places)
        var pieces: [WordInline] = [], offset = 0
        for inline in inlines {
            guard case .text(let text, let style) = inline else {
                pieces.append(inline)
                offset += inline.units.count
                continue
            }
            var part = String.UnicodeScalarView()
            for scalar in text.unicodeScalars {
                if places.contains(offset), !part.isEmpty {
                    pieces.append(.text(String(part), style))
                    part = String.UnicodeScalarView()
                }
                part.append(scalar)
                offset += 1
            }
            pieces.append(.text(String(part), style))
        }
        return pieces
    }

    // MARK: Links

    private mutating func put(_ element: XMLElement) {
        endLink()
        elements.append(element)
    }

    private mutating func endLink() {
        guard let link, !linked.isEmpty else { return }
        var element = XMLElement("w:hyperlink", [], linked.map(XMLNode.element))
        if let source = link.source {
            element.attributes = shared.sources.links[source].attributes
        } else if link.address.hasPrefix("#") {
            element["w:anchor"] = String(link.address.dropFirst())
        } else {
            element["r:id"] = shared.relationships.add("hyperlink", toLink: link.target)
        }
        elements.append(element)
        linked = []
        self.link = nil
    }

    private mutating func write(_ inline: WordInline) {
        let runs = runs(for: inline)
        guard let link = inline.style.link else {
            runs.forEach { put($0) }
            return
        }
        if link != self.link { endLink() }
        self.link = link
        linked += runs
    }

    // MARK: Runs

    private mutating func runs(for inline: WordInline) -> [XMLElement] {
        let properties = properties(of: inline.style)
        switch inline {
        case .text(let text, _): return [run(properties, Self.children(of: text))]
        case .pause(let kind, _):
            return [run(properties, [XMLElement("w:br", ["w:type": kind == .line ? nil : kind.rawValue])])]
        case .picture(let picture, _): return pictureRuns(picture, properties)
        case .kept(let kept, _):
            guard let source = kept.source else {
                guard kept.kind == .pageNumber else { return [] }
                return [XMLElement("w:fldSimple", ["w:instr": " PAGE "], [run(properties, Self.children(of: "1"))])]
            }
            let isCopy = !shared.used.insert(source).inserted
            // A footnote belongs to one place only.
            if isCopy, kept.kind == .note { return [] }
            return shared.sources.inlines[source].map { isCopy ? renumbered($0) : $0 }
        }
    }

    private func run(_ properties: XMLElement?, _ children: [XMLElement]) -> XMLElement {
        XMLElement("w:r", [:], [properties].compactMap(\.self) + children)
    }

    private func properties(of style: WordTextStyle) -> XMLElement? {
        let original = style.look.map { shared.sources.looks[$0] }
        var properties = style.applied(to: original, fonts: shared.styles.fonts)
        if let link = style.link, link.source == nil, style.look == nil {
            // A new link looks as links usually do.
            if let style = shared.styles.named("hyperlink", kind: "character") {
                properties = properties.setting(
                    XMLElement("w:rStyle", ["w:val": style.id]), order: WordTextStyle.order
                )
            } else {
                var look = style
                look.color = style.color ?? "0563C1"
                look.underline = style.underline ?? "single"
                properties = look.applied(to: nil, fonts: shared.styles.fonts)
            }
        }
        return properties.children.isEmpty ? nil : properties
    }

    /// Some letters are elements in Word.
    private static func children(of text: String) -> [XMLElement] {
        let names: [Unicode.Scalar: String] = [
            "\t": "w:tab", "\n": "w:br", "\u{2011}": "w:noBreakHyphen", "\u{AD}": "w:softHyphen",
        ]
        var children: [XMLElement] = [], part = String.UnicodeScalarView()
        func endPart() {
            guard !part.isEmpty else { return }
            children.append(XMLElement("w:t", [XMLAttribute("xml:space", "preserve")], [.text(String(part))]))
            part = String.UnicodeScalarView()
        }
        for scalar in text.unicodeScalars {
            guard let name = names[scalar] else {
                part.append(scalar)
                continue
            }
            endPart()
            children.append(XMLElement(name))
        }
        endPart()
        return children
    }

    // MARK: Pictures

    private mutating func pictureRuns(_ picture: WordPicture, _ properties: XMLElement?) -> [XMLElement] {
        let width = Self.units(picture.width), height = Self.units(picture.height)
        guard let source = picture.source else {
            guard let part = shared.media[picture.media] else { return [] }
            shared.pictures += 1
            let drawing = PictureXML.drawing(
                id: shared.pictures, reference: shared.relationships.add("image", to: part), width: width,
                height: height, description: picture.description, isStrict: shared.isStrict
            )
            return [run(properties, [drawing])]
        }
        let isCopy = !shared.used.insert(source).inserted
        return shared.sources.inlines[source].map { run in
            PictureXML.changed(isCopy ? renumbered(run) : run, to: picture)
        }
    }

    static func units(_ points: Double) -> Int { Int((min(max(points, 1), 1600) * 12_700).rounded()) }

    /// A copy needs numbers of its own.
    private mutating func renumbered(_ element: XMLElement) -> XMLElement {
        var copy = element
        if copy.name == "wp:docPr" {
            shared.pictures += 1
            copy["id"] = String(shared.pictures)
        }
        copy["wp14:anchorId"] = nil
        copy["wp14:editId"] = nil
        copy["w14:paraId"] = nil
        copy.children = copy.children.map { node in
            if case .element(let child) = node { .element(renumbered(child)) } else { node }
        }
        return copy
    }
}

/// Pictures in the language of drawings.
enum PictureXML {
    static func drawing(
        id: Int, reference: String, width: Int, height: Int, description: String, isStrict: Bool
    ) -> XMLElement {
        let main = isStrict
            ? "http://purl.oclc.org/ooxml/drawingml/" : "http://schemas.openxmlformats.org/drawingml/2006/"
        let size: KeyValuePairs<String, String?> = ["cx": String(width), "cy": String(height)]
        let name = "Picture \(id)"
        let picture = XMLElement("pic:pic", ["xmlns:pic": main + "picture"], [
            XMLElement("pic:nvPicPr", [:], [
                XMLElement("pic:cNvPr", ["id": String(id), "name": name]), XMLElement("pic:cNvPicPr"),
            ]),
            XMLElement("pic:blipFill", [:], [
                XMLElement("a:blip", ["r:embed": reference]),
                XMLElement("a:stretch", [:], [XMLElement("a:fillRect")]),
            ]),
            XMLElement("pic:spPr", [:], [
                XMLElement("a:xfrm", [:], [XMLElement("a:off", ["x": "0", "y": "0"]), XMLElement("a:ext", size)]),
                XMLElement("a:prstGeom", ["prst": "rect"], [XMLElement("a:avLst")]),
            ]),
        ])
        let graphic = XMLElement("a:graphic", ["xmlns:a": main + "main"], [
            XMLElement("a:graphicData", ["uri": main + "picture"], [picture]),
        ])
        let inline = XMLElement("wp:inline", [
            "xmlns:wp": main + "wordprocessingDrawing",
            "xmlns:r": WordTemplates.references(isStrict: isStrict),
            "distT": "0", "distB": "0", "distL": "0", "distR": "0",
        ], [
            XMLElement("wp:extent", size),
            XMLElement("wp:docPr", ["id": String(id), "name": name, "descr": description.isEmpty ? nil : description]),
            XMLElement("wp:cNvGraphicFramePr"),
            graphic,
        ])
        return XMLElement("w:drawing", [:], [inline])
    }

    /// Changes the size and the description where they are written, also in the form for older programs.
    static func changed(_ element: XMLElement, to picture: WordPicture) -> XMLElement {
        let size = (width: InlineWriter.units(picture.width), height: InlineWriter.units(picture.height))
        var isDone = false
        return described(resized(element, width: size.width, height: size.height), picture, &isDone)
    }

    /// - Parameter isDone: whether the old form of the picture has been found. A group can contain other shapes.
    private static func described(
        _ element: XMLElement, _ picture: WordPicture, _ isDone: inout Bool
    ) -> XMLElement {
        var copy = element
        switch copy.name {
        case "wp:docPr":
            if (copy["descr"] ?? "") != picture.description { copy["descr"] = picture.description }
            return copy
        case "v:shape":
            guard !isDone, let image = copy.descendants("v:imagedata").first else { return copy }
            isDone = true
            copy["style"] = copy["style"].map { VMLStyle.resized($0, width: picture.width, height: picture.height) }
            let old = copy["alt"] ?? image["o:title"] ?? ""
            if old != picture.description { copy["alt"] = picture.description }
            return copy
        // A drawing can contain other drawings. Those are not the picture.
        case "a:graphic", "w:txbxContent": return copy
        default: break
        }
        copy.children = copy.children.map { node in
            if case .element(let child) = node { .element(described(child, picture, &isDone)) } else { node }
        }
        return copy
    }

    /// A difference that nobody can see is none.
    private static func resized(_ element: XMLElement, width: Int, height: Int) -> XMLElement {
        var copy = element
        // Only the picture itself, not what else a group may contain.
        if ["wp:extent", "a:ext"].contains(copy.name), let oldWidth = copy.whole("cx"),
           let oldHeight = copy.whole("cy") {
            if abs(oldWidth - width) > 6_350 { copy["cx"] = String(width) }
            if abs(oldHeight - height) > 6_350 { copy["cy"] = String(height) }
            return copy
        }
        copy.children = copy.children.map { node in
            if case .element(let child) = node {
                .element(resized(child, width: width, height: height))
            } else {
                node
            }
        }
        return copy
    }
}

/// The look of pictures from before 2007, such as "width:160pt;height:50pt".
enum VMLStyle {
    /// In points.
    static func length(_ name: String, in style: String) -> Double {
        for rule in style.split(separator: ";") {
            guard let value = value(name, in: rule) else { continue }
            let number = Double(value.prefix { $0.isNumber || $0 == "." }) ?? 0
            return value.hasSuffix("in") ? number * 72 : number
        }
        return 0
    }

    private static func value(_ name: String, in rule: Substring) -> String? {
        let parts = rule.split(separator: ":").map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 && parts[0] == name ? parts[1] : nil
    }

    static func resized(_ style: String, width: Double, height: Double) -> String {
        let new = [("width", width), ("height", height)].filter { name, value in
            abs(length(name, in: style) - value) > 0.5
        }
        if new.isEmpty { return style }
        let others = style.split(separator: ";").filter { rule in
            !new.contains { name, _ in value(name, in: rule) != nil }
        }
        return (others.map(String.init) + new.map { "\($0):\(FileNumber.text($1))pt" }).joined(separator: ";")
    }
}
