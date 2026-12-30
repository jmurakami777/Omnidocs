import OOXMLCore

/// Animations name the shapes that they move. Without the shape, PowerPoint would want to repair the file.
enum SlideTiming {
    private static let actions: Set = [
        "p:set", "p:anim", "p:animEffect", "p:animMotion", "p:animRot", "p:animScale", "p:animClr", "p:cmd",
        "p:video", "p:audio",
    ]

    static func without(shape id: Int, _ slide: XMLElement) -> XMLElement {
        cleaned(slide) { $0["spid"] == String(id) }
    }

    /// Animations of single paragraphs that are not there any more.
    static func without(paragraphsFrom count: Int, of id: Int, _ slide: XMLElement) -> XMLElement {
        cleaned(slide) { target in
            guard target["spid"] == String(id), let range = target.at("p:txEl", "p:pRg") else { return false }
            return range["end"].flatMap { Int($0) } ?? 0 >= count
        }
    }

    private static func cleaned(_ slide: XMLElement, _ isGone: (XMLElement) -> Bool) -> XMLElement {
        guard let timing = slide.first("p:timing") else { return slide }
        var new = timing
        if let list = timing.first("p:tnLst") {
            let steps = list.elements.compactMap { pruned($0, isGone) }
            guard !steps.isEmpty else { return slide.removing("p:timing") }
            new = new.setting(XMLElement("p:tnLst", list.attributes, steps.map(XMLNode.element)))
        }
        if let list = timing.first("p:bldLst") {
            let kept = list.elements.filter { !isGone($0) }
            new = kept.isEmpty ? new.removing("p:bldLst")
                : new.setting(XMLElement("p:bldLst", list.attributes, kept.map(XMLNode.element)))
        }
        return slide.setting(new)
    }

    private static func isAimed(_ xml: XMLElement, _ isGone: (XMLElement) -> Bool) -> Bool {
        xml.descendants("p:spTgt").contains(where: isGone)
    }

    private static func pruned(_ xml: XMLElement, _ isGone: (XMLElement) -> Bool) -> XMLElement? {
        let inner = xml.first("p:cTn")
        if actions.contains(xml.name) { return isAimed(xml, isGone) ? nil : xml }
        // One effect has several actions that belong together.
        if inner?["presetID"] != nil, isAimed(xml, isGone) { return nil }
        // It began with a touch on the shape.
        if xml.name == "p:seq", let start = inner?.first("p:stCondLst"), isAimed(start, isGone) { return nil }
        guard isAimed(xml, isGone) else { return xml }
        var copy = xml
        copy.children = xml.children.compactMap { node in
            guard case .element(let child) = node else { return node }
            return pruned(child, isGone).map(XMLNode.element)
        }
        let lost = ["p:childTnLst", "p:cTn"].contains { xml.first($0) != nil && copy.first($0) == nil }
        return lost || (xml.name == "p:childTnLst" && copy.elements.isEmpty) ? nil : copy
    }
}
