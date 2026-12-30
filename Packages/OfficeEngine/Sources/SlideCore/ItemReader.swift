#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import OOXMLCore

/// Reads the shapes of one slide, layout or master.
struct ItemReader {
    let context: SlideContext
    /// `p:defaultTextStyle` of the file.
    let defaults: XMLElement?
    let tableStyles: [String: XMLElement]
    var fields = SlideFields()
    /// Reads other parts, such as the saved drawing of SmartArt.
    let load: (PartName) -> (xml: XMLElement, relationships: Relationships)?

    private var theme: SlideTheme { context.theme }

    /// The space of a group, in which its children have their places.
    struct Space {
        var frame: SlideFrame
        var start: CGPoint
        var size: CGSize
        var fill = SlideFill.none

        func place(_ child: SlideFrame) -> SlideFrame {
            var new = child
            var (across, down) = (scale(frame.width, size.width), scale(frame.height, size.height))
            let left = frame.x + (child.x - start.x) * across, top = frame.y + (child.y - start.y) * down
            let middle = CGPoint(x: left + child.width * across / 2, y: top + child.height * down / 2)
            // What is turned on its side becomes wider when the group becomes higher.
            let turn = abs(child.rotation.truncatingRemainder(dividingBy: 180))
            if turn >= 45, turn < 135 { swap(&across, &down) }
            (new.width, new.height) = (child.width * across, child.height * down)
            var center = middle
            if frame.isMirrored {
                center.x = 2 * frame.center.x - center.x
                new.isMirrored.toggle()
            }
            if frame.isUpsideDown {
                center.y = 2 * frame.center.y - center.y
                new.isUpsideDown.toggle()
            }
            if frame.isMirrored != frame.isUpsideDown { new.rotation = -new.rotation }
            center = SlideFrame.turned(center, around: frame.center, by: frame.rotation)
            new.rotation += frame.rotation
            (new.x, new.y) = (center.x - new.width / 2, center.y - new.height / 2)
            return new
        }

        private func scale(_ length: Double, _ own: Double) -> Double { own > 0 ? length / own : 1 }
    }

    // MARK: List

    /// - Parameter withPlaceholders: those of layouts and masters only show where something can be.
    func items(_ shapes: [XMLElement], in space: Space? = nil, withPlaceholders: Bool) -> [SlideItem] {
        shapes.compactMap { shape in
            let shape = Self.chosen(shape)
            if !withPlaceholders, SlideContext.placeholder(shape) != nil { return nil }
            return item(shape, in: space, withPlaceholders: withPlaceholders)
        }
    }

    /// New kinds of shapes bring a picture along for programs that do not know them.
    static func chosen(_ xml: XMLElement) -> XMLElement {
        guard xml.name == "mc:AlternateContent" else { return xml }
        let old = xml.first("mc:Fallback")?.elements.first
        return old ?? xml.first("mc:Choice")?.elements.first ?? xml
    }

    private func item(_ xml: XMLElement, in space: Space?, withPlaceholders: Bool) -> SlideItem? {
        switch xml.name {
        case "p:sp", "p:cxnSp": return shape(xml, in: space)
        case "p:pic": return picture(xml, in: space)
        case "p:grpSp": return group(xml, in: space, withPlaceholders: withPlaceholders)
        case "p:graphicFrame": return frame(xml, in: space)
        case "p:contentPart": return nil
        default: return nil
        }
    }

    private func start(_ xml: XMLElement, _ frame: SlideFrame, _ content: SlideItem.Content) -> SlideItem? {
        let details = xml.elements.first { $0.name.hasPrefix("p:nv") }?.first("p:cNvPr")
        if ["1", "true"].contains(details?["hidden"]) { return nil }
        return SlideItem(
            id: details?.whole("id") ?? 0, name: details?["name"] ?? "", explanation: details?["descr"],
            frame: frame, content: content
        )
    }

    static func frame(_ xml: XMLElement?) -> SlideFrame? {
        guard let xml, let size = xml.first("a:ext"), let start = xml.first("a:off"),
            let width = Length.read(size["cx"]), let height = Length.read(size["cy"]),
            let x = Length.read(start["x"]), let y = Length.read(start["y"]) else { return nil }
        var frame = SlideFrame(x: x, y: y, width: max(width, 0), height: max(height, 0))
        frame.rotation = (xml.decimal("rot") ?? 0) / 60_000
        frame.isMirrored = ["1", "true"].contains(xml["flipH"])
        frame.isUpsideDown = ["1", "true"].contains(xml["flipV"])
        return frame
    }

    // MARK: Shapes

    private func shape(_ xml: XMLElement, in space: Space?) -> SlideItem? {
        let placeholder = SlideContext.placeholder(xml), models = placeholder.map(context.models) ?? []
        let chain = [xml] + models
        guard let own = chain.lazy.compactMap({ Self.frame($0.at("p:spPr", "a:xfrm")) }).first,
            var item = start(xml, space?.place(own) ?? own, .shape) else { return nil }
        item.isConnector = xml.name == "p:cxnSp"
        let geometry = chain.lazy.compactMap { ShapeGeometry($0.first("p:spPr"), size: item.frame.size) }.first
            ?? .rectangle(item.frame.size)
        item.paths = geometry.paths
        item.textBox = geometry.text
        paint(&item, chain, style: xml.first("p:style"), group: space?.fill ?? .none)
        if let body = xml.first("p:txBody"), !item.isConnector {
            item.text = text(body, placeholder, models, style: xml.first("p:style"))
        }
        item.placeholder = placeholder
        if let placeholder, item.isEmptyPlaceholder, let model = models.first?.first("p:txBody") {
            item.placeholder?.prompt = text(model, placeholder, Array(models.dropFirst()), style: nil)
        }
        return item
    }

    /// Fill, line and shadow: of the shape itself, of its models, or of the style in the theme.
    private func paint(_ item: inout SlideItem, _ chain: [XMLElement], style: XMLElement?, group: SlideFill) {
        let looks = chain.compactMap { $0.first("p:spPr") }
        let fillStyle = style?.first("a:fillRef"), lineStyle = style?.first("a:lnRef")
        item.fill = looks.lazy.compactMap { context.reader.fill(in: $0, group: group) }.first
            ?? fillStyle.flatMap { style in
                theme.fill(Self.index(style)).flatMap { themeReader(style).fill($0) }
            } ?? .none
        let usual = lineStyle.flatMap { style in themeReader(style).line(theme.line(Self.index(style))) }
        item.line = looks.lazy.compactMap { $0.first("a:ln") }.first.map { context.reader.line($0, usual: usual) }
            ?? usual
        let effectStyle = style?.first("a:effectRef")
        let effects = looks.lazy.compactMap { $0.first("a:effectLst") }.first
        item.shadow = effects.map(context.reader.shadow) ?? effectStyle.flatMap { style in
            themeReader(style).shadow(theme.effect(Self.index(style)))
        }
    }

    private static func index(_ style: XMLElement) -> Int { style.whole("idx") ?? 0 }

    private func themeReader(_ style: XMLElement) -> LookReader {
        context.themeReader(context.colors.color(in: style))
    }

    private func text(
        _ body: XMLElement, _ placeholder: SlidePlaceholder?, _ models: [XMLElement], style: XMLElement?
    ) -> SlideText {
        var reader = textReader(placeholder)
        reader.lists += models.reversed().compactMap { $0.at("p:txBody", "a:lstStyle") }
        if let style = style?.first("a:fontRef") {
            let color = context.colors.color(in: style), fonts = style["idx"] == "major" ? theme.major : theme.minor
            reader.letters = { look in
                if let color { look.color = color }
                (look.font, look.eastAsianFont) = (fonts.latin, fonts.eastAsian)
            }
        }
        return reader.text(body, bodies: models.reversed().map { $0.at("p:txBody", "a:bodyPr") })
    }

    func textReader(_ placeholder: SlidePlaceholder?) -> TextReader {
        let styles = context.master.root.first("p:txStyles")
        let own: XMLElement? = switch placeholder?.kind {
        case .title, .ctrTitle: styles?.first("p:titleStyle")
        case nil, .dt, .ftr, .sldNum, .hdr, .sldImg: styles?.first("p:otherStyle")
        default: styles?.first("p:bodyStyle")
        }
        let lists = placeholder == nil ? [own, defaults] : [defaults, own]
        return TextReader(lists: lists.compactMap(\.self), theme: theme, reader: context.reader, fields: fields)
    }

    // MARK: Pictures and groups

    private func picture(_ xml: XMLElement, in space: Space?) -> SlideItem? {
        let models = SlideContext.placeholder(xml).map(context.models) ?? [], chain = [xml] + models
        guard let own = chain.lazy.compactMap({ Self.frame($0.at("p:spPr", "a:xfrm")) }).first else { return nil }
        let picture = xml.first("p:blipFill").flatMap(context.reader.picture)
        let frame = space?.place(own) ?? own
        guard var item = start(xml, frame, picture.map(SlideItem.Content.picture) ?? .other("Picture")) else {
            return nil
        }
        item.paths = (ShapeGeometry(xml.first("p:spPr"), size: frame.size) ?? .rectangle(frame.size)).paths
        paint(&item, chain, style: xml.first("p:style"), group: space?.fill ?? .none)
        item.placeholder = SlideContext.placeholder(xml)
        return item
    }

    private func group(_ xml: XMLElement, in space: Space?, withPlaceholders: Bool) -> SlideItem? {
        let look = xml.first("p:grpSpPr"), place = look?.first("a:xfrm"), own = Self.frame(place)
        let frame = own.map { space?.place($0) ?? $0 }
        let start = place?.first("a:chOff"), size = place?.first("a:chExt")
        let inner = frame.map { frame in
            Space(
                frame: frame, start: CGPoint(x: Length.read(start?["x"]) ?? 0, y: Length.read(start?["y"]) ?? 0),
                size: CGSize(width: Length.read(size?["cx"]) ?? 0, height: Length.read(size?["cy"]) ?? 0),
                fill: context.reader.fill(in: look, group: space?.fill ?? .none) ?? space?.fill ?? .none
            )
        }
        let children = items(xml.elements, in: inner ?? space, withPlaceholders: withPlaceholders)
        guard let first = children.first?.frame.bounds else { return nil }
        let around = children.reduce(first) { $0.union($1.frame.bounds) }
        return self.start(xml, frame ?? SlideFrame(
            x: around.minX, y: around.minY, width: around.width, height: around.height
        ), .group(children))
    }

    // MARK: Tables, charts and the rest

    private func frame(_ xml: XMLElement, in space: Space?) -> SlideItem? {
        let models = SlideContext.placeholder(xml).map(context.models) ?? []
        let places = [xml.first("p:xfrm")] + models.map { $0.at("p:spPr", "a:xfrm") }
        guard let own = places.lazy.compactMap({ Self.frame($0) }).first,
            let data = xml.at("a:graphic", "a:graphicData") else { return nil }
        let frame = space?.place(own) ?? own
        if let table = data.first("a:tbl") {
            let reader = TableReader(items: self, styles: tableStyles)
            return start(xml, frame, .table(reader.table(table)))
        }
        if let id = data.first("c:chart")?["r:id"], let part = context.relationships[id]?.part {
            return start(xml, frame, .chart(part))
        }
        if let drawing = drawing(data, frame) { return start(xml, frame, .group(drawing)) }
        if let picture = data.descendants("p:pic").first.flatMap({ self.picture($0, in: nil) }) {
            var item = start(xml, frame, picture.content)
            item?.paths = ShapeGeometry.rectangle(frame.size).paths
            return item
        }
        let kind = data["uri"]?.split(separator: "/").last.map(String.init) ?? ""
        return start(xml, frame, .other(["diagram": "SmartArt", "ole": "Object"][kind] ?? "Object"))
    }

    /// PowerPoint saves how SmartArt looked the last time.
    private func drawing(_ data: XMLElement, _ frame: SlideFrame) -> [SlideItem]? {
        guard let ids = data.elements.first(where: { $0.name.hasSuffix(":relIds") }), let id = ids["r:dm"],
            let model = context.relationships[id]?.part.flatMap(load) else { return nil }
        let link = model.xml.descendants("dsp:dataModelExt").first?["relId"]
        guard let part = link.flatMap({ context.relationships[$0]?.part }) ?? context.relationships
            .first("diagramDrawing")?.part, let drawing = load(part),
            let tree = drawing.xml.first("dsp:spTree") else { return nil }
        let own = SlideContext(
            root: XMLElement("p:sld"), relationships: drawing.relationships, theme: theme,
            themeRelationships: context.themeRelationships, colors: context.colors, base: .context(context.master)
        )
        // Such a drawing has no other drawings inside. One that names itself would never end.
        let reader = ItemReader(
            context: own, defaults: defaults, tableStyles: tableStyles, fields: fields, load: { _ in nil }
        )
        let space = Space(frame: frame, start: .zero, size: frame.size)
        let items = reader.items(tree.elements.map(Self.asSlide), in: space, withPlaceholders: false)
        return items.isEmpty ? nil : items
    }

    /// The drawing calls the same things "dsp:sp" that a slide calls "p:sp".
    private static func asSlide(_ xml: XMLElement) -> XMLElement {
        var copy = xml
        if copy.name.hasPrefix("dsp:") { copy.name = "p:" + copy.name.dropFirst(4) }
        copy.children = copy.children.map { if case .element(let child) = $0 { .element(asSlide(child)) } else { $0 } }
        return copy
    }
}
