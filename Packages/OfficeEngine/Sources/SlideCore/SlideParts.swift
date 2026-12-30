import OOXMLCore

/// Pieces of slides.
enum SlideParts {
    static let names: [XMLAttribute] = [
        XMLAttribute("xmlns:a", "http://schemas.openxmlformats.org/drawingml/2006/main"),
        XMLAttribute("xmlns:r", "http://schemas.openxmlformats.org/officeDocument/2006/relationships"),
        XMLAttribute("xmlns:p", "http://schemas.openxmlformats.org/presentationml/2006/main"),
    ]

    static func root(_ name: String, _ children: [XMLElement]) -> XMLElement {
        XMLElement(name, names, children.map(XMLNode.element))
    }

    static func tree(_ shapes: [XMLElement]) -> XMLElement {
        let zero = { (name: String, x: String, y: String) in XMLElement(name, [x: "0", y: "0"]) }
        let place = XMLElement("a:xfrm", [:], [
            zero("a:off", "x", "y"), zero("a:ext", "cx", "cy"), zero("a:chOff", "x", "y"), zero("a:chExt", "cx", "cy"),
        ])
        let names = XMLElement("p:nvGrpSpPr", [:], [
            XMLElement("p:cNvPr", ["id": "1", "name": ""]), XMLElement("p:cNvGrpSpPr"), XMLElement("p:nvPr"),
        ])
        return XMLElement("p:spTree", [:], [names, XMLElement("p:grpSpPr", [:], [place])] + shapes)
    }

    /// An empty slide with the places that its layout has.
    /// - Parameter neighbor: when it shows a number, date or footer, the new slide does as well.
    static func slide(on layout: [XMLElement], beside neighbor: XMLElement?) -> XMLElement {
        let beside = neighbor?.at("p:cSld", "p:spTree")?.elements ?? []
        var shapes: [XMLElement] = [], number = 2
        for model in layout {
            guard let kind = SlideContext.placeholder(model)?.kind else { continue }
            if kind.isSmall {
                let same = beside.first { SlideContext.placeholder($0)?.kind == kind }
                guard same != nil, let text = model.first("p:txBody") ?? same?.first("p:txBody") else { continue }
                shapes.append(placeholder(model, number, text))
            } else {
                shapes.append(placeholder(model, number, body([XMLElement("a:p")])))
            }
            number += 1
        }
        return root("p:sld", [
            XMLElement("p:cSld", [:], [tree(shapes)]),
            XMLElement("p:clrMapOvr", [:], [XMLElement("a:masterClrMapping")]),
        ])
    }

    static func body(_ paragraphs: [XMLElement], frame: XMLElement = XMLElement("a:bodyPr")) -> XMLElement {
        XMLElement("p:txBody", [:], [frame, XMLElement("a:lstStyle")] + paragraphs)
    }

    private static func placeholder(_ model: XMLElement, _ number: Int, _ text: XMLElement) -> XMLElement {
        let place = model.elements.first { $0.name.hasPrefix("p:nv") }?.at("p:nvPr", "p:ph") ?? XMLElement("p:ph")
        let names = XMLElement("p:nvSpPr", [:], [
            XMLElement("p:cNvPr", ["id": String(number), "name": ShapeTree.details(model)?["name"] ?? "Placeholder"]),
            XMLElement("p:cNvSpPr", [:], [XMLElement("a:spLocks", ["noGrp": "1"])]),
            XMLElement("p:nvPr", [:], [place]),
        ])
        return XMLElement("p:sp", [:], [names, XMLElement("p:spPr"), text])
    }

    static func withoutLink(_ id: String, _ xml: XMLElement) -> XMLElement {
        var copy = xml
        copy.children = xml.children.compactMap { node in
            guard case .element(let child) = node else { return node }
            let isLink = ["a:hlinkClick", "a:hlinkHover", "a:hlinkMouseOver"].contains(child.name)
            return isLink && child["r:id"] == id ? nil : .element(withoutLink(id, child))
        }
        return copy
    }
}
