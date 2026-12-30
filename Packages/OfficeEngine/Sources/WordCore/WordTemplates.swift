import Foundation
import OOXMLCore

/// What a file gets that does not have it yet.
enum WordTemplates {
    static func references(isStrict: Bool) -> String {
        isStrict
            ? "http://purl.oclc.org/ooxml/officeDocument/relationships"
            : "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    }

    /// The outermost element of a new part.
    static func root(_ name: String, isStrict: Bool, _ children: [XMLElement] = []) -> XMLElement {
        XMLElement(name, [
            "xmlns:w": isStrict
                ? "http://purl.oclc.org/ooxml/wordprocessingml/main"
                : "http://schemas.openxmlformats.org/wordprocessingml/2006/main",
            "xmlns:r": references(isStrict: isStrict),
        ], children)
    }

    // MARK: Styles

    /// - Parameter base: the style for ordinary text.
    /// - Returns: the names that are the same in all languages, the usual numbers, and the styles.
    static func styles(basedOn base: String?) -> [(name: String, id: String, element: XMLElement)] {
        let sizes = [16.0, 14, 13, 12, 12, 12]
        let headings = sizes.enumerated().map { index, size in
            let level = index + 1
            return (
                "heading \(level)", "Heading\(level)",
                style("heading \(level)", basedOn: base, size: size, isItalic: level > 4, paragraph: [
                    XMLElement("w:keepNext"), XMLElement("w:keepLines"),
                    XMLElement("w:spacing", ["w:before": level == 1 ? "360" : "240", "w:after": "120"]),
                    XMLElement("w:outlineLvl", ["w:val": String(index)]),
                ])
            )
        }
        let title = style("title", basedOn: base, size: 18, isItalic: false, paragraph: [
            XMLElement("w:spacing", ["w:after": "240"]), XMLElement("w:ind", ["w:firstLine": "0"]),
            XMLElement("w:jc", ["w:val": "center"]),
        ])
        return headings + [("title", "Title", title.setting(XMLElement("w:name", ["w:val": "Title"])))]
    }

    private static func style(
        _ name: String, basedOn base: String?, size: Double, isItalic: Bool, paragraph: [XMLElement]
    ) -> XMLElement {
        let halves = String(Int(size * 2))
        let slant = isItalic ? [XMLElement("w:i"), XMLElement("w:iCs")] : []
        let next = base.map { [XMLElement("w:basedOn", ["w:val": $0]), XMLElement("w:next", ["w:val": $0])] } ?? []
        return XMLElement("w:style", ["w:type": "paragraph"], [XMLElement("w:name", ["w:val": name])] + next + [
            XMLElement("w:uiPriority", ["w:val": "9"]), XMLElement("w:qFormat"),
            XMLElement("w:pPr", [:], paragraph),
            XMLElement("w:rPr", [:], [XMLElement("w:b"), XMLElement("w:bCs")] + slant + [
                XMLElement("w:sz", ["w:val": halves]), XMLElement("w:szCs", ["w:val": halves]),
            ]),
        ])
    }

    // MARK: A new file

    /// An empty page in the format that offices use here: A4, Times New Roman 12.
    static func document() -> OfficePackage {
        let type = "application/vnd.openxmlformats-officedocument.wordprocessingml."
        var package = OfficePackage()
        let document = PartName("/word/document.xml"), styles = PartName("/word/styles.xml")
        let settings = PartName("/word/settings.xml")
        var root = Relationships(of: nil), references = Relationships(of: document)
        _ = root.add("officeDocument", to: document)
        _ = references.add("styles", to: styles)
        _ = references.add("settings", to: settings)
        let setup = XMLElement("w:sectPr", [:], [
            XMLElement("w:pgSz", ["w:w": "11906", "w:h": "16838"]),
            XMLElement("w:pgMar", [
                "w:top": "1418", "w:right": "1418", "w:bottom": "1418", "w:left": "1418", "w:header": "709",
                "w:footer": "709", "w:gutter": "0",
            ]),
        ])
        let body = XMLElement("w:body", [:], [XMLElement("w:p"), setup])
        package.set(root, of: nil)
        package.set(references, of: document)
        package.set(self.root("w:document", isStrict: false, [body]), for: document, type: type + "document.main+xml")
        package.set(newStyles, for: styles, type: type + "styles+xml")
        package.set(self.root("w:settings", isStrict: false, [
            XMLElement("w:defaultTabStop", ["w:val": "708"]),
            XMLElement("w:compat", [:], [
                XMLElement("w:compatSetting", [
                    "w:name": "compatibilityMode", "w:uri": "http://schemas.microsoft.com/office/word", "w:val": "15",
                ]),
            ]),
        ]), for: settings, type: type + "settings+xml")
        return package
    }

    private static var newStyles: XMLElement {
        let font = "Times New Roman"
        let text = XMLElement("w:rPr", [:], [
            XMLElement("w:rFonts", ["w:ascii": font, "w:eastAsia": font, "w:hAnsi": font, "w:cs": font]),
            XMLElement("w:sz", ["w:val": "24"]), XMLElement("w:szCs", ["w:val": "24"]),
            XMLElement("w:lang", ["w:val": "en-US", "w:eastAsia": "ko-KR", "w:bidi": "ar-SA"]),
        ])
        let defaults = XMLElement("w:docDefaults", [:], [
            XMLElement("w:rPrDefault", [:], [text]), XMLElement("w:pPrDefault"),
        ])
        let normal = XMLElement("w:style", ["w:type": "paragraph", "w:default": "1", "w:styleId": "Normal"], [
            XMLElement("w:name", ["w:val": "Normal"]), XMLElement("w:qFormat"),
        ])
        let letters = XMLElement(
            "w:style", ["w:type": "character", "w:default": "1", "w:styleId": "DefaultParagraphFont"], [
                XMLElement("w:name", ["w:val": "Default Paragraph Font"]), XMLElement("w:uiPriority", ["w:val": "1"]),
                XMLElement("w:semiHidden"),
            ]
        )
        let sides = ["top": "0", "left": "108", "bottom": "0", "right": "108"]
        let table = XMLElement("w:style", ["w:type": "table", "w:default": "1", "w:styleId": "TableNormal"], [
            XMLElement("w:name", ["w:val": "Normal Table"]), XMLElement("w:uiPriority", ["w:val": "99"]),
            XMLElement("w:semiHidden"),
            XMLElement("w:tblPr", [:], [
                XMLElement("w:tblInd", ["w:w": "0", "w:type": "dxa"]),
                XMLElement("w:tblCellMar", [:], ["top", "left", "bottom", "right"].map {
                    XMLElement("w:" + $0, ["w:w": sides[$0], "w:type": "dxa"])
                }),
            ]),
        ])
        return root("w:styles", isStrict: false, [defaults, normal, letters, table])
    }
}
