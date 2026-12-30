import OOXMLCore

/// One slide, layout or master with everything that its looks need.
struct SlideContext: Sendable {
    let root: XMLElement
    let relationships: Relationships
    let theme: SlideTheme
    /// Pictures in the styles of a theme.
    let themeRelationships: Relationships
    let colors: ColorNames
    /// The part below: the layout of a slide, the master of a layout.
    indirect enum Base: Sendable { case none, context(SlideContext) }
    let base: Base

    var below: SlideContext? { if case .context(let context) = base { context } else { nil } }
    var master: SlideContext { below?.master ?? self }
    var reader: LookReader { LookReader(colors: colors, relationships: relationships) }

    /// - Parameter color: the color that a shape has chosen for a style of the theme.
    func themeReader(_ color: SlideColor?) -> LookReader {
        LookReader(colors: colors.with(color), relationships: themeRelationships)
    }

    var shapes: [XMLElement] { root.at("p:cSld", "p:spTree")?.elements ?? [] }

    /// What "tx1" and the other names stand for, when this part says it.
    static func map(_ root: XMLElement) -> [String: String]? {
        let own = root.first("p:clrMap") ?? root.at("p:clrMapOvr", "a:overrideClrMapping")
        guard let own, !own.attributes.isEmpty else { return nil }
        return Dictionary(own.attributes.map { ($0.name, $0.value) }) { first, _ in first }
    }

    /// Nil when the part leaves it to the one below.
    var ownBackground: SlideFill? {
        guard let background = root.at("p:cSld", "p:bg") else { return nil }
        if let own = background.first("p:bgPr") { return reader.fill(in: own) }
        guard let style = background.first("p:bgRef"), let index = style["idx"].flatMap({ Int($0) }),
            let fill = theme.fill(index) else { return nil }
        return themeReader(colors.color(in: style)).fill(fill)
    }

    var background: SlideFill { ownBackground ?? below?.background ?? .color(.white) }

    /// Whether the pictures and shapes of the parts below are shown.
    var showsBelow: Bool { !["0", "false"].contains(root["showMasterSp"]) }

    // MARK: Placeholders

    static func placeholder(_ shape: XMLElement) -> SlidePlaceholder? {
        let names = ["p:nvSpPr", "p:nvPicPr", "p:nvGraphicFramePr"]
        guard let xml = names.lazy.compactMap({ shape.at($0, "p:nvPr", "p:ph") }).first else { return nil }
        let kind = xml["type"].flatMap(SlidePlaceholder.Kind.init) ?? .obj
        return SlidePlaceholder(kind: kind, index: xml["idx"].flatMap { Int($0) } ?? 0)
    }

    /// The same placeholder in the parts below, the nearest one first.
    func models(of placeholder: SlidePlaceholder) -> [XMLElement] {
        guard let below else { return [] }
        let found = below.model(of: placeholder), next = found.flatMap(Self.placeholder) ?? placeholder
        return (found.map { [$0] } ?? []) + below.models(of: next)
    }

    private func model(of placeholder: SlidePlaceholder) -> XMLElement? {
        let candidates = shapes.compactMap { shape in Self.placeholder(shape).map { (shape, $0) } }
        if below != nil {
            // A layout: the number decides, or the kind for titles and the like.
            if placeholder.index > 0, let found = candidates.first(where: { $0.1.index == placeholder.index }) {
                return found.0
            }
            return candidates.first { Self.usual($0.1.kind) == Self.usual(placeholder.kind) }?.0
        }
        return candidates.first { Self.usual($0.1.kind) == Self.usual(placeholder.kind) }?.0
    }

    /// A master has only one title and one text.
    private static func usual(_ kind: SlidePlaceholder.Kind) -> SlidePlaceholder.Kind {
        switch kind {
        case .title, .ctrTitle: .title
        case .dt, .ftr, .sldNum, .hdr, .sldImg: kind
        default: .body
        }
    }
}

extension SlideContext {
    /// A slide on a layout, or a layout on a master.
    init(root: XMLElement, relationships: Relationships, on below: SlideContext) {
        var colors = below.colors
        colors.map = Self.map(root) ?? colors.map
        self.init(
            root: root, relationships: relationships, theme: below.theme,
            themeRelationships: below.themeRelationships, colors: colors, base: .context(below)
        )
    }
}
