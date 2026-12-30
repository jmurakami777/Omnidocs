#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// A presentation. Changes go into the XML of the file, so everything that the app does not know stays.
/// A copy costs nothing until one of them changes: that is how changes are taken back.
public struct Deck: Sendable {
    public struct Slide: Identifiable, Equatable, Sendable {
        /// Stays the same as long as the slide exists.
        public let id: Int
        /// How the presentation calls it.
        let relationship: String
        let part: PartName
        var xml: XMLElement { didSet { isChanged = true } }
        var relationships: Relationships { didSet { isChanged = true } }
        fileprivate(set) var isChanged = false

        init(id: Int, relationship: String, part: PartName, xml: XMLElement, relationships: Relationships) {
            (self.id, self.relationship, self.part) = (id, relationship, part)
            (self.xml, self.relationships) = (xml, relationships)
        }

        /// It stays in the file, but is left out when the slides are shown.
        public var isHidden: Bool { ["0", "false"].contains(xml["show"]) }

        var layout: PartName? { relationships.first("slideLayout")?.part }

        func saved() -> Slide {
            var copy = self
            copy.isChanged = false
            return copy
        }
    }

    /// In points.
    public static let usualSize = CGSize(width: 960, height: 540)

    var package: OfficePackage
    let main: PartName
    var presentation: XMLElement { didSet { isChanged = true } }
    var relationships: Relationships { didSet { isChanged = true } }
    /// The presentation itself.
    private(set) var isChanged = false
    public internal(set) var slides: [Slide]
    /// Another one as soon as the theme or a master is different, because then all slides look different.
    public private(set) var lookID = UUID()
    /// Layouts and masters, ready for the slides on them.
    private(set) var contexts: [PartName: SlideContext] = [:]
    /// In the order of the file: the layouts of each master.
    private(set) var layoutParts: [PartName] = []
    private var tableStyles: [String: XMLElement] = [:]
    /// Of the slides, in points.
    public let size: CGSize

    // MARK: Opening

    public init(_ file: URL) throws(OfficeError) {
        try self.init(OfficePackage(file))
    }

    init(_ package: OfficePackage) throws(OfficeError) {
        let (main, type) = try package.mainPart()
        guard type.contains("presentationml") || type.contains("ms-powerpoint") else { throw .otherFormat }
        guard let presentation = try package.xml(of: main) else { throw .damaged }
        let relationships = try package.relationships(of: main)
        (self.package, self.main, self.presentation) = (package, main, presentation)
        self.relationships = relationships
        let size = presentation.first("p:sldSz")
        self.size = CGSize(
            width: max(Length.read(size?["cx"]) ?? Self.usualSize.width, 1),
            height: max(Length.read(size?["cy"]) ?? Self.usualSize.height, 1)
        )
        slides = []
        for entry in presentation.first("p:sldIdLst")?.all("p:sldId") ?? [] {
            guard let id = entry["id"].flatMap({ Int($0) }), let link = entry["r:id"],
                let part = relationships[link]?.part, let xml = try package.xml(of: part) else { continue }
            slides.append(Slide(
                id: id, relationship: link, part: part, xml: ShapeNumbers.unique(xml),
                relationships: try package.relationships(of: part)
            ))
        }
        try readContexts()
        let styles = try relationships.first("tableStyles")?.part.flatMap { part throws(OfficeError) in
            try package.xml(of: part)
        }
        tableStyles = Dictionary((styles?.all("a:tblStyle") ?? []).map { ($0["styleId"] ?? "", $0) }) { $1 }
    }

    /// Also after the theme has changed.
    mutating func readContexts() throws(OfficeError) {
        lookID = UUID()
        contexts = [:]
        layoutParts = []
        let masters = presentation.first("p:sldMasterIdLst")?.all("p:sldMasterId") ?? []
        for master in masters.compactMap({ $0["r:id"].flatMap { relationships[$0]?.part } }) {
            guard let context = try masterContext(master), let xml = try package.xml(of: master) else { continue }
            contexts[master] = context
            for layout in xml.first("p:sldLayoutIdLst")?.all("p:sldLayoutId") ?? [] {
                guard let part = layout["r:id"].flatMap({ context.relationships[$0]?.part }),
                    let root = try package.xml(of: part) else { continue }
                let relationships = try package.relationships(of: part)
                contexts[part] = SlideContext(root: root, relationships: relationships, on: context)
                layoutParts.append(part)
            }
        }
    }

    private func masterContext(_ part: PartName) throws(OfficeError) -> SlideContext? {
        guard let root = try package.xml(of: part) else { return nil }
        let relationships = try package.relationships(of: part), theme = relationships.first("theme")?.part
        var look = SlideTheme(nil), links = Relationships(of: theme)
        if let theme {
            look = SlideTheme(try package.xml(of: theme))
            links = try package.relationships(of: theme)
        }
        return SlideContext(
            root: root, relationships: relationships, theme: look, themeRelationships: links,
            colors: ColorNames(theme: look.colors, map: SlideContext.map(root) ?? ColorNames.usualMap), base: .none
        )
    }

    // MARK: Looking

    public func index(of slide: Int) -> Int? { slides.firstIndex { $0.id == slide } }

    func context(of slide: Slide) -> SlideContext {
        let below = slide.layout.flatMap { contexts[$0] } ?? layoutParts.first.flatMap { contexts[$0] }
        guard let below else {
            let theme = SlideTheme(nil)
            return SlideContext(
                root: slide.xml, relationships: slide.relationships, theme: theme,
                themeRelationships: Relationships(of: nil), colors: ColorNames(theme: theme.colors), base: .none
            )
        }
        return SlideContext(root: slide.xml, relationships: slide.relationships, on: below)
    }

    /// - Parameter today: for dates that change each day. Nil: as they were saved.
    public func scene(of id: Int, today: Date? = nil) -> SlideScene? {
        guard let index = index(of: id) else { return nil }
        let context = context(of: slides[index])
        let first = presentation["firstSlideNum"].flatMap { Int($0) } ?? 1
        return scene(context, SlideFields(number: first + index, today: today))
    }

    /// An empty slide, to choose from.
    public func scene(ofLayout part: PartName) -> SlideScene? {
        contexts[part].map { scene($0, SlideFields()) }
    }

    private func scene(_ context: SlideContext, _ fields: SlideFields) -> SlideScene {
        var behind: [SlideItem] = [], place: SlideContext? = context.showsBelow ? context.below : nil
        while let below = place {
            behind = reader(below, fields).items(below.shapes, withPlaceholders: false) + behind
            place = below.showsBelow ? below.below : nil
        }
        return SlideScene(
            size: size, background: context.background, behind: behind,
            items: reader(context, fields).items(context.shapes, withPlaceholders: true)
        )
    }

    private func reader(_ context: SlideContext, _ fields: SlideFields) -> ItemReader {
        let package = package
        return ItemReader(
            context: context, defaults: presentation.first("p:defaultTextStyle"), tableStyles: tableStyles,
            fields: fields
        ) { part in
            guard let xml = try? package.xml(of: part), let links = try? package.relationships(of: part) else {
                return nil
            }
            return (xml, links)
        }
    }

    /// The bytes of a picture.
    public func data(of part: PartName) throws(OfficeError) -> Data? { try package.data(of: part) }

    /// The XML of a chart.
    func chartXML(_ part: PartName) -> XMLElement? { try? package.xml(of: part) }

    /// The name of a part that came with the file stands for the same picture as long as the file is open. New
    /// pictures can get a name that another one had before somebody took that back.
    public func pictureKey(_ part: PartName) -> String {
        guard package.isChanged(part), let data = try? package.data(of: part) else { return part.path }
        return "\(part.path) \(data.count) \(data.hashValue)"
    }

    // MARK: Saving

    /// `target` must not exist yet.
    public func write(to target: URL) throws(OfficeError) {
        try saved().package.write(to: target)
    }

    /// Everything that has changed is in the package again.
    func saved() throws(OfficeError) -> Deck {
        var copy = self
        for slide in slides where slide.isChanged {
            copy.package.set(slide.xml, for: slide.part, type: OfficeType.slide)
            copy.package.set(slide.linksInUse, of: slide.part)
        }
        if isChanged {
            copy.package.set(presentation, for: main)
            copy.package.set(relationships, of: main)
        }
        copy.slides = slides.map { $0.saved() }
        copy.isChanged = false
        if isChanged || slides.contains(where: \.isChanged) { try PackageSweeper.sweep(&copy.package) }
        return copy
    }
}

/// What kind of part it is, for `[Content_Types].xml`.
enum OfficeType {
    private static let start = "application/vnd.openxmlformats-officedocument."
    static let slide = start + "presentationml.slide+xml"
    static let notes = start + "presentationml.notesSlide+xml"
    static let notesMaster = start + "presentationml.notesMaster+xml"
    static let presentation = start + "presentationml.presentation.main+xml"
    static let master = start + "presentationml.slideMaster+xml"
    static let layout = start + "presentationml.slideLayout+xml"
    static let theme = start + "theme+xml"
}
