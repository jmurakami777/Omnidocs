import Foundation
import OOXMLCore

extension Deck.Design {
    /// Colors and fonts to choose from. Calibri is not on the iPhone: there, a similar font is shown.
    public static let office = Deck.Design(id: "Office", colors: [
        0x000000, 0xFFFFFF, 0x44546A, 0xE7E6E6, 0x4472C4, 0xED7D31,
        0xA5A5A5, 0xFFC000, 0x5B9BD5, 0x70AD47, 0x0563C1, 0x954F72,
    ], titleFont: "Calibri Light", textFont: "Calibri")

    public static let all = [
        office,
        Deck.Design(id: "Garden", colors: [
            0x1B2B22, 0xFFFFFF, 0x1F4D3A, 0xF1F5EC, 0x2E7D5B, 0xC9A227,
            0x8C3B2E, 0x5E8C61, 0x3F6C8A, 0x9A7B4F, 0x1D6FA5, 0x7A4E8A,
        ], titleFont: "Georgia", textFont: "Verdana"),
        Deck.Design(id: "Evening", colors: [
            0x111827, 0xFFFFFF, 0x1E2A4A, 0xEEF1F8, 0x3B5BDB, 0xF08C00,
            0x0CA678, 0xE03131, 0x7048E8, 0x1098AD, 0x1971C2, 0x862E9C,
        ], titleFont: "Trebuchet MS", textFont: "Arial"),
        Deck.Design(id: "Paper", colors: [
            0x2B2320, 0xFFFFFF, 0x5B3A29, 0xF7F1E8, 0xB4532A, 0x2F6F73,
            0xD9A441, 0x6B7A3A, 0x7B3F61, 0x4A5D7E, 0x9C4221, 0x6B4C7A,
        ], titleFont: "Times New Roman", textFont: "Georgia"),
        Deck.Design(id: "Plain", colors: [
            0x000000, 0xFFFFFF, 0x333333, 0xF2F2F2, 0x1A1A1A, 0xC1121F,
            0x666666, 0x003049, 0x999999, 0xF77F00, 0x003049, 0x666666,
        ], titleFont: "Arial", textFont: "Arial"),
    ]
}

/// A new presentation with one empty title slide.
enum DeckTemplate {
    private struct Place {
        let kind: String
        var index: Int?
        let title: String
        /// In points on a slide of 960 by 540.
        let x, y, width, height: Double
        var words = "Click to add text"
        var list = ""
        var frame = ""
    }

    private struct LayoutPlan {
        let name, type: String
        let places: [Place]
    }

    static func package(_ design: Deck.Design) throws(OfficeError) -> OfficePackage {
        var package = OfficePackage()
        let main = PartName("/ppt/presentation.xml"), master = PartName("/ppt/slideMasters/slideMaster1.xml")
        let theme = PartName("/ppt/theme/theme1.xml"), slide = PartName("/ppt/slides/slide1.xml")
        var root = Relationships(of: nil), links = Relationships(of: main), below = Relationships(of: master)
        _ = root.add("officeDocument", to: main)
        _ = links.add("slideMaster", to: master)
        _ = links.add("slide", to: slide)
        _ = links.add("theme", to: theme)
        for (number, plan) in layouts.enumerated() {
            let part = PartName("/ppt/slideLayouts/slideLayout\(number + 1).xml")
            var up = Relationships(of: part)
            _ = up.add("slideMaster", to: master)
            _ = below.add("slideLayout", to: part)
            package.set(try xml(layout(plan)), for: part, type: OfficeType.layout)
            package.set(up, of: part)
        }
        _ = below.add("theme", to: theme)
        package.set(self.theme(design), for: theme, type: OfficeType.theme)
        package.set(try xml(masterText), for: master, type: OfficeType.master)
        package.set(try xml(presentation), for: main, type: OfficeType.presentation)
        var first = Relationships(of: slide)
        _ = first.add("slideLayout", to: PartName("/ppt/slideLayouts/slideLayout1.xml"))
        let shapes = try xml(layout(layouts[0])).at("p:cSld", "p:spTree")?.elements ?? []
        package.set(SlideParts.slide(on: shapes, beside: nil), for: slide, type: OfficeType.slide)
        package.set(root, of: nil)
        package.set(links, of: main)
        package.set(below, of: master)
        package.set(first, of: slide)
        return package
    }

    /// The texts here are our own, so they are always right.
    private static func xml(_ text: String) throws(OfficeError) -> XMLElement {
        do { return try XMLElement(Data(text.utf8)) } catch { throw .damaged }
    }

    private static let names = SlideParts.names.map { "\($0.name)=\"\($0.value)\"" }.joined(separator: " ")
    private static let emptyGroup = """
        <p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr><p:grpSpPr><a:xfrm>\
        <a:off x="0" y="0"/><a:ext cx="0" cy="0"/><a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>
        """

    private static var presentation: String {
        let levels = (1...9).map { level in
            """
            <a:lvl\(level)pPr marL="\((level - 1) * 457_200)" algn="l" defTabSz="914400"><a:defRPr sz="1800">\
            <a:solidFill><a:schemeClr val="tx1"/></a:solidFill><a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/>\
            <a:cs typeface="+mn-cs"/></a:defRPr></a:lvl\(level)pPr>
            """
        }
        return """
            <p:presentation \(names)><p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/>\
            </p:sldMasterIdLst><p:sldIdLst><p:sldId id="256" r:id="rId2"/></p:sldIdLst>\
            <p:sldSz cx="12192000" cy="6858000"/><p:notesSz cx="6858000" cy="9144000"/>\
            <p:defaultTextStyle>\(levels.joined())</p:defaultTextStyle></p:presentation>
            """
    }

    // MARK: Master and layouts

    private static let small = [
        Place(kind: "dt", index: 10, title: "Date", x: 66, y: 500.5, width: 216, height: 28.75, words: ""),
        Place(kind: "ftr", index: 11, title: "Footer", x: 318, y: 500.5, width: 324, height: 28.75, words: ""),
        Place(kind: "sldNum", index: 12, title: "Slide Number", x: 678, y: 500.5, width: 216, height: 28.75),
    ]
    private static let title = Place(
        kind: "title", title: "Title", x: 66, y: 28.75, width: 828, height: 104.375, words: "Click to add title"
    )

    private static let layouts: [LayoutPlan] = {
        func body(_ index: Int, _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> Place {
            Place(kind: "", index: index, title: "Content \(index)", x: x, y: y, width: width, height: height)
        }
        func head(_ index: Int, _ x: Double) -> Place {
            Place(
                kind: "body", index: index, title: "Text \(index)", x: x, y: 132, width: 406, height: 65,
                list: plainList(24, bold: true), frame: " anchor=\"b\""
            )
        }
        let center = Place(
            kind: "ctrTitle", title: "Title", x: 120, y: 88, width: 720, height: 188, words: "Click to add title",
            list: "<a:lvl1pPr algn=\"ctr\"><a:defRPr sz=\"6000\"/></a:lvl1pPr>", frame: " anchor=\"b\""
        )
        let under = Place(
            kind: "subTitle", index: 1, title: "Subtitle", x: 120, y: 283, width: 720, height: 130,
            words: "Click to add subtitle", list: plainList(24, side: "ctr")
        )
        let section = Place(
            kind: "title", title: "Title", x: 65, y: 135, width: 828, height: 225, words: "Click to add title",
            list: "<a:lvl1pPr><a:defRPr sz=\"6000\"/></a:lvl1pPr>", frame: " anchor=\"b\""
        )
        let sectionText = Place(
            kind: "body", index: 1, title: "Text", x: 65, y: 361, width: 828, height: 118, list: plainList(24)
        )
        return [
            LayoutPlan(name: "Title Slide", type: "title", places: [center, under]),
            LayoutPlan(name: "Title and Content", type: "obj", places: [title, body(1, 66, 143.75, 828, 342.625)]),
            LayoutPlan(name: "Section Header", type: "secHead", places: [section, sectionText]),
            LayoutPlan(name: "Two Content", type: "twoObj", places: [
                title, body(1, 66, 143.75, 408, 342.625), body(2, 486, 143.75, 408, 342.625),
            ]),
            LayoutPlan(name: "Comparison", type: "twoTxTwoObj", places: [
                title, head(1, 67), body(2, 67, 197, 406, 290), head(3, 486), body(4, 486, 197, 406, 290),
            ]),
            LayoutPlan(name: "Title Only", type: "titleOnly", places: [title]),
            LayoutPlan(name: "Blank", type: "blank", places: []),
        ]
    }()

    /// Text without bullets.
    private static func plainList(_ size: Int, bold: Bool = false, side: String = "l") -> String {
        let weight = bold ? " b=\"1\"" : ""
        return """
            <a:lvl1pPr marL="0" indent="0" algn="\(side)"><a:buNone/><a:defRPr sz="\(size * 100)"\(weight)/></a:lvl1pPr>
            """
    }

    private static func layout(_ plan: LayoutPlan) -> String {
        let shapes = (plan.places + small).enumerated().map { shape($1, number: $0 + 2, isMaster: false) }
        return """
            <p:sldLayout \(names) type="\(plan.type)" preserve="1"><p:cSld name="\(plan.name)"><p:spTree>\(emptyGroup)\
            \(shapes.joined())</p:spTree></p:cSld><p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr></p:sldLayout>
            """
    }

    private static func shape(_ place: Place, number: Int, isMaster: Bool) -> String {
        let kind = place.kind.isEmpty ? "" : " type=\"\(place.kind)\""
        let index = place.index.map { " idx=\"\($0)\"" } ?? ""
        let small = ["dt", "ftr", "sldNum"].contains(place.kind) ? " sz=\"quarter\"" : ""
        let words = place.kind == "sldNum" ? slideNumber
            : place.words.isEmpty ? "<a:endParaRPr/>" : "<a:r><a:rPr/><a:t>\(place.words)</a:t></a:r>"
        let area = """
            <a:xfrm><a:off x="\(Length.write(place.x))" y="\(Length.write(place.y))"/>\
            <a:ext cx="\(Length.write(place.width))" cy="\(Length.write(place.height))"/></a:xfrm>
            """
        return """
            <p:sp><p:nvSpPr><p:cNvPr id="\(number)" name="\(place.title) \(number)"/><p:cNvSpPr><a:spLocks noGrp="1"/>\
            </p:cNvSpPr><p:nvPr><p:ph\(kind)\(small)\(index)/></p:nvPr></p:nvSpPr><p:spPr>\(area)\
            \(isMaster ? "<a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom>" : "")</p:spPr>\
            <p:txBody><a:bodyPr\(place.frame)><a:normAutofit/></a:bodyPr><a:lstStyle>\(place.list)</a:lstStyle>\
            <a:p>\(words)</a:p></p:txBody></p:sp>
            """
    }

    private static let slideNumber = """
        <a:fld id="{B6F15528-21DE-4FAA-801E-634DDDAF4B2B}" type="slidenum"><a:rPr/><a:t>‹#›</a:t></a:fld>
        """

    private static var masterText: String {
        let gray = "<a:solidFill><a:schemeClr val=\"tx1\"><a:tint val=\"75000\"/></a:schemeClr></a:solidFill>"
        let sides = ["l", "ctr", "r"]
        let lower = zip(small, sides).map { place, side in
            var place = place
            place.list = "<a:lvl1pPr algn=\"\(side)\"><a:defRPr sz=\"1200\">\(gray)</a:defRPr></a:lvl1pPr>"
            place.frame = " anchor=\"ctr\""
            return place
        }
        var head = title
        head.frame = " anchor=\"ctr\""
        let body = Place(
            kind: "body", index: 1, title: "Text", x: 66, y: 143.75, width: 828, height: 342.625
        )
        let shapes = ([head, body] + lower).enumerated().map { shape($1, number: $0 + 2, isMaster: true) }
        let links = layouts.indices.map { "<p:sldLayoutId id=\"\(2_147_483_649 + $0)\" r:id=\"rId\($0 + 1)\"/>" }
        return """
            <p:sldMaster \(names)><p:cSld><p:bg><p:bgRef idx="1001"><a:schemeClr val="bg1"/></p:bgRef></p:bg>\
            <p:spTree>\(emptyGroup)\(shapes.joined())</p:spTree></p:cSld><p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" \
            tx2="dk2" accent1="accent1" accent2="accent2" accent3="accent3" accent4="accent4" accent5="accent5" \
            accent6="accent6" hlink="hlink" folHlink="folHlink"/><p:sldLayoutIdLst>\(links.joined())\
            </p:sldLayoutIdLst><p:txStyles>\(titleStyle)<p:bodyStyle>\(bodyLevels)</p:bodyStyle><p:otherStyle>\
            <a:defPPr><a:defRPr/></a:defPPr></p:otherStyle></p:txStyles></p:sldMaster>
            """
    }

    private static let titleStyle = """
        <p:titleStyle><a:lvl1pPr algn="l" defTabSz="914400"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:spcBef>\
        <a:spcPct val="0"/></a:spcBef><a:buNone/><a:defRPr sz="4400"><a:solidFill><a:schemeClr val="tx1"/>\
        </a:solidFill><a:latin typeface="+mj-lt"/><a:ea typeface="+mj-ea"/><a:cs typeface="+mj-cs"/></a:defRPr>\
        </a:lvl1pPr></p:titleStyle>
        """

    private static var bodyLevels: String {
        (1...9).map { level in
            let size = [2_800, 2_400, 2_000][min(level - 1, 2)] - (level > 3 ? 200 : 0)
            return """
                <a:lvl\(level)pPr marL="\(228_600 + (level - 1) * 457_200)" indent="-228600" algn="l" \
                defTabSz="914400"><a:lnSpc><a:spcPct val="90000"/></a:lnSpc><a:spcBef>\
                <a:spcPts val="\(level == 1 ? 1_000 : 500)"/></a:spcBef><a:buFont typeface="Arial"/>\
                <a:buChar char="•"/><a:defRPr sz="\(size)"><a:solidFill><a:schemeClr val="tx1"/></a:solidFill>\
                <a:latin typeface="+mn-lt"/><a:ea typeface="+mn-ea"/><a:cs typeface="+mn-cs"/></a:defRPr>\
                </a:lvl\(level)pPr>
                """
        }.joined()
    }

    // MARK: Theme

    static func theme(_ design: Deck.Design) -> XMLElement {
        func fonts(_ name: String, _ font: String) -> XMLElement {
            XMLElement(name, [:], [
                XMLElement("a:latin", ["typeface": font]), XMLElement("a:ea", ["typeface": ""]),
                XMLElement("a:cs", ["typeface": ""]),
            ])
        }
        let color = XMLElement("a:solidFill", [:], [XMLElement("a:schemeClr", ["val": "phClr"])])
        let lines = ["6350", "12700", "19050"].map { width in
            XMLElement("a:ln", ["w": width, "cap": "flat", "cmpd": "sng", "algn": "ctr"], [
                color, XMLElement("a:prstDash", ["val": "solid"]), XMLElement("a:miter", ["lim": "800000"]),
            ])
        }
        let effects = (1...3).map { _ in XMLElement("a:effectStyle", [:], [XMLElement("a:effectLst")]) }
        let styles = XMLElement("a:fmtScheme", ["name": "Office"], [
            XMLElement("a:fillStyleLst", [:], [color, color, color]), XMLElement("a:lnStyleLst", [:], lines),
            XMLElement("a:effectStyleLst", [:], effects), XMLElement("a:bgFillStyleLst", [:], [color, color, color]),
        ])
        let parts = XMLElement("a:themeElements", [:], [
            ThemeWriter.colors(design), XMLElement("a:fontScheme", ["name": design.id], [
                fonts("a:majorFont", design.titleFont), fonts("a:minorFont", design.textFont),
            ]), styles,
        ])
        return XMLElement("a:theme", ["xmlns:a": SlideParts.names[0].value, "name": design.id], [
            parts, XMLElement("a:objectDefaults"), XMLElement("a:extraClrSchemeLst"),
        ])
    }

    // MARK: Notes

    private static func notesShape(_ kind: String, _ index: String, _ number: Int, _ look: [XMLElement]) -> XMLElement {
        let isPicture = kind == "sldImg"
        let fixed = isPicture ? "1" : nil
        let lock = XMLElement("a:spLocks", ["noGrp": "1", "noRot": fixed, "noChangeAspect": fixed])
        let names = XMLElement("p:nvSpPr", [:], [
            XMLElement("p:cNvPr", ["id": String(number), "name": isPicture ? "Slide Image" : "Notes"]),
            XMLElement("p:cNvSpPr", [:], [lock]),
            XMLElement("p:nvPr", [:], [XMLElement("p:ph", ["type": kind, "idx": index])]),
        ])
        let text = isPicture ? [] : [SlideParts.body([XMLElement("a:p")])]
        return XMLElement("p:sp", [:], [names, XMLElement("p:spPr", [:], look)] + text)
    }

    static let notesPage = SlideParts.root("p:notes", [
        XMLElement("p:cSld", [:], [SlideParts.tree([
            notesShape("sldImg", "4294967295", 2, []), notesShape("body", "1", 3, []),
        ])]),
        XMLElement("p:clrMapOvr", [:], [XMLElement("a:masterClrMapping")]),
    ])

    static let notesMaster: XMLElement = {
        func look(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> [XMLElement] {
            [
                XMLElement("a:xfrm", [:], [
                    XMLElement("a:off", ["x": String(x), "y": String(y)]),
                    XMLElement("a:ext", ["cx": String(width), "cy": String(height)]),
                ]),
                XMLElement("a:prstGeom", ["prst": "rect"], [XMLElement("a:avLst")]),
            ]
        }
        let color = XMLElement("p:bgRef", ["idx": "1001"], [XMLElement("a:schemeClr", ["val": "bg1"])])
        let map = ColorNames.usualMap.sorted { $0.key < $1.key }.map { XMLAttribute($0.key, $0.value) }
        return SlideParts.root("p:notesMaster", [
            XMLElement("p:cSld", [:], [XMLElement("p:bg", [:], [color]), SlideParts.tree([
                notesShape("sldImg", "2", 2, look(685_800, 1_143_000, 5_486_400, 3_086_100)),
                notesShape("body", "3", 3, look(685_800, 4_400_550, 5_486_400, 3_600_450)),
            ])]),
            XMLElement("p:clrMap", map),
        ])
    }()
}

extension Deck {
    /// A new presentation with one slide for a title.
    public init(_ design: Design) {
        // The parts are written in this file, and tests open them.
        guard let package = try? DeckTemplate.package(design), let deck = try? Deck(package) else {
            preconditionFailure("The template of a new presentation cannot be read.")
        }
        self = deck
    }
}
