import OOXMLCore

/// Writes the place of a shape.
enum FrameWriter {
    static let lookOrder = [
        "a:xfrm", "a:custGeom", "a:prstGeom", "a:noFill", "a:solidFill", "a:gradFill", "a:blipFill", "a:pattFill",
        "a:grpFill", "a:ln", "a:effectLst", "a:effectDag", "a:scene3d", "a:sp3d", "a:extLst",
    ]

    /// - Parameter old: where the shape was, because the rows and columns of a table have lengths of their own.
    static func write(_ frame: SlideFrame, to shape: XMLElement, old: SlideFrame) -> XMLElement {
        switch shape.name {
        case "p:graphicFrame":
            let moved = shape.changing("p:xfrm", order: ["p:nvGraphicFramePr", "p:xfrm", "a:graphic"]) {
                place(frame, in: $0)
            }
            let (across, down) = (scale(frame.width, old.width), scale(frame.height, old.height))
            return across == 1 && down == 1 ? moved : table(moved, across, down)
        case "p:grpSp": return shape.changing("p:grpSpPr") { look in
            look.changing("a:xfrm", order: lookOrder) { group(frame, in: $0) }
        }
        default: return shape.changing("p:spPr") { look in
            look.changing("a:xfrm", order: lookOrder) { place(frame, in: $0) }
        }
        }
    }

    private static func scale(_ new: Double, _ old: Double) -> Double { old > 0 ? new / old : 1 }

    private static func place(_ frame: SlideFrame, in xml: XMLElement) -> XMLElement {
        var xml = xml
        let turn = frame.rotation.truncatingRemainder(dividingBy: 360)
        let angle = Int(((turn < 0 ? turn + 360 : turn) * 60_000).rounded())
        xml["rot"] = angle == 0 || angle == 21_600_000 ? nil : String(angle)
        xml["flipH"] = frame.isMirrored ? "1" : nil
        xml["flipV"] = frame.isUpsideDown ? "1" : nil
        let order = ["a:off", "a:ext", "a:chOff", "a:chExt"]
        let start = XMLElement("a:off", ["x": Length.write(frame.x), "y": Length.write(frame.y)])
        let size = XMLElement("a:ext", [
            "cx": Length.write(max(frame.width, 0)), "cy": Length.write(max(frame.height, 0)),
        ])
        return xml.setting(start, order: order).setting(size, order: order)
    }

    /// The shapes in a group keep their own numbers. Only the space around them changes.
    private static func group(_ frame: SlideFrame, in xml: XMLElement) -> XMLElement {
        var new = place(frame, in: xml)
        for (inner, outer) in [("a:chOff", "a:off"), ("a:chExt", "a:ext")] where new.first(inner) == nil {
            guard let same = xml.first(outer) ?? new.first(outer) else { continue }
            new = new.setting(XMLElement(inner, same.attributes, []))
        }
        return new
    }

    private static func table(_ frame: XMLElement, _ across: Double, _ down: Double) -> XMLElement {
        frame.changing("a:graphic") { graphic in
            graphic.changing("a:graphicData") { data in
                guard let table = data.first("a:tbl") else { return data }
                var new = table.changing("a:tblGrid") { scaled($0, "a:gridCol", "w", across) }
                new = scaled(new, "a:tr", "h", down)
                return data.setting(new)
            }
        }
    }

    private static func scaled(_ xml: XMLElement, _ name: String, _ length: String, _ scale: Double) -> XMLElement {
        var copy = xml
        copy.children = xml.children.map { node in
            guard case .element(var child) = node, child.name == name else { return node }
            if let old = child[length].flatMap({ Double($0) }) { child[length] = String(Int((old * scale).rounded())) }
            return .element(child)
        }
        return copy
    }
}

/// The XML of things that somebody adds.
enum NewShapes {
    static func shape(_ kind: Deck.NewItem, _ number: Int, _ frame: SlideFrame) -> XMLElement {
        switch kind {
        case .text:
            return base("p:sp", "p:cNvSpPr", number, "TextBox \(number)", ["txBox": "1"], [
                look(frame, "rect", [XMLElement("a:noFill")]),
                SlideParts.body([XMLElement("a:p")], frame: XMLElement("a:bodyPr", ["wrap": "square"], [
                    XMLElement("a:spAutoFit"),
                ])),
            ])
        case .shape(let name):
            let frameLook = XMLElement("a:bodyPr", ["rtlCol": "0", "anchor": "ctr"])
            let paragraph = XMLElement("a:p", [:], [XMLElement("a:pPr", ["algn": "ctr"])])
            // Braces are lines, although they have an area.
            let isLine = name.hasSuffix("Brace") || name.hasSuffix("Bracket")
            return base("p:sp", "p:cNvSpPr", number, "Shape \(number)", [:], [
                look(frame, name, []),
                isLine ? style(line: "1", fill: "0", text: "tx1") : style(line: "2", fill: "1", text: "lt1"),
                SlideParts.body([paragraph], frame: frameLook),
            ])
        case .line(let isArrow):
            let head = isArrow ? [XMLElement("a:tailEnd", ["type": "triangle"])] : []
            let line = XMLElement("a:ln", ["w": "19050"], head)
            return base("p:cxnSp", "p:cNvCxnSpPr", number, "Line \(number)", [:], [
                look(frame, isArrow ? "straightConnector1" : "line", [line]), style(line: "1", fill: "0", text: "tx1"),
            ])
        }
    }

    static func picture(_ link: String, _ number: Int, _ frame: SlideFrame, _ explanation: String) -> XMLElement {
        let names = XMLElement("p:nvPicPr", [:], [
            XMLElement("p:cNvPr", ["id": String(number), "name": "Picture \(number)", "descr": explanation]),
            XMLElement("p:cNvPicPr", [:], [XMLElement("a:picLocks", ["noChangeAspect": "1"])]), XMLElement("p:nvPr"),
        ])
        let fill = XMLElement("p:blipFill", [:], [
            XMLElement("a:blip", ["r:embed": link]), XMLElement("a:stretch", [:], [XMLElement("a:fillRect")]),
        ])
        return XMLElement("p:pic", [:], [names, fill, look(frame, "rect", [])])
    }

    private static func base(
        _ name: String, _ kind: String, _ number: Int, _ title: String, _ details: KeyValuePairs<String, String?>,
        _ parts: [XMLElement]
    ) -> XMLElement {
        let names = XMLElement(name == "p:sp" ? "p:nvSpPr" : "p:nvCxnSpPr", [:], [
            XMLElement("p:cNvPr", ["id": String(number), "name": title]), XMLElement(kind, details),
            XMLElement("p:nvPr"),
        ])
        return XMLElement(name, [:], [names] + parts)
    }

    private static func look(_ frame: SlideFrame, _ shape: String, _ rest: [XMLElement]) -> XMLElement {
        let preset = XMLElement("a:prstGeom", ["prst": shape], [XMLElement("a:avLst")])
        let empty = XMLElement("p:sp", [:], [XMLElement("p:spPr", [:], [preset] + rest)])
        return FrameWriter.write(frame, to: empty, old: frame).first("p:spPr") ?? XMLElement("p:spPr")
    }

    private static func style(line: String, fill: String, text: String) -> XMLElement {
        func part(_ name: String, _ index: String, _ color: String) -> XMLElement {
            XMLElement(name, ["idx": index], [XMLElement("a:schemeClr", ["val": color])])
        }
        return XMLElement("p:style", [:], [
            part("a:lnRef", line, "accent1"), part("a:fillRef", fill, "accent1"), part("a:effectRef", "0", "accent1"),
            part("a:fontRef", "minor", text),
        ])
    }
}
