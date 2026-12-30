import OOXMLCore

/// How a list counts, for the editor page.
struct PageList: Codable, Equatable, Sendable {
    struct Level: Codable, Equatable, Sendable {
        /// Word's name, such as "decimal" or "bullet".
        var format: String
        /// "%1.%2." or a bullet.
        var text: String
        var start: Int
        var indent: Double?
        var first: Double?
        var css: String?
    }

    /// Lists with the same group go on counting where another one has stopped.
    var group: String
    var levels: [Level]
    /// Levels that begin anew when this list appears for the first time.
    var restarts: [Int] = []
}

/// The lists of a file (`numbering.xml`).
struct WordNumbering: Sendable {
    static let type = "application/vnd.openxmlformats-officedocument.wordprocessingml.numbering+xml"

    private(set) var xml: XMLElement
    private(set) var isChanged = false
    /// What the editor calls its new lists, and their numbers in the file.
    private var added: [String: String] = [:]

    init(_ xml: XMLElement?, isStrict: Bool = false) {
        self.xml = xml ?? WordTemplates.root("w:numbering", isStrict: isStrict)
    }

    // MARK: For the page

    func lists(styles: WordStyles) -> [String: PageList] {
        let numbers = xml.all("w:num")
        let groups = Dictionary(xml.all("w:abstractNum").map { ($0["w:abstractNumId"] ?? "", $0) }) { old, _ in old }
        var lists: [String: PageList] = [:]
        for number in numbers {
            guard let id = number["w:numId"], var group = number.first("w:abstractNumId")?["w:val"],
                  var definition = groups[group] else { continue }
            // Some lists only say: "like the style with this name".
            if let link = definition.first("w:numStyleLink")?["w:val"],
               let other = styles[link]?.element.at("w:pPr", "w:numPr", "w:numId")?["w:val"],
               let target = numbers.first(where: { $0["w:numId"] == other })?.first("w:abstractNumId")?["w:val"],
               let linked = groups[target] {
                group = target
                definition = linked
            }
            lists[id] = Self.list(definition, group: group, number: number, fonts: styles.fonts)
        }
        return lists
    }

    private static func list(
        _ definition: XMLElement, group: String, number: XMLElement, fonts: ThemeFonts
    ) -> PageList {
        var list = PageList(group: group, levels: [])
        let changes = number.all("w:lvlOverride")
        for index in 0..<9 {
            let change = changes.first { $0["w:ilvl"] == String(index) }
            let level = change?.first("w:lvl") ?? definition.all("w:lvl").first { $0["w:ilvl"] == String(index) }
            guard let level else { break }
            list.levels.append(self.level(level, fonts: fonts))
            if let start = change?.first("w:startOverride")?["w:val"].flatMap(Int.init) {
                list.levels[index].start = start
                list.restarts.append(index)
            }
        }
        return list
    }

    private static func level(_ level: XMLElement, fonts: ThemeFonts) -> PageList.Level {
        let layout = WordLayout(level.first("w:pPr"))
        var css = PageCSS()
        css.add(text: level.first("w:rPr"), fonts: fonts)
        // The letters of these fonts are replaced by others.
        css["font-family"] = nil
        return PageList.Level(
            format: level.first("w:numFmt")?["w:val"] ?? "decimal",
            text: SymbolFonts.readable(level.first("w:lvlText")?["w:val"] ?? ""),
            start: level.first("w:start")?["w:val"].flatMap(Int.init) ?? 0,
            indent: layout.indent, first: layout.firstLine, css: css.text
        )
    }

    // MARK: New lists

    /// The lists that the editor can begin. It calls them "bullet-1", "number-2" and "outline-3".
    static let templates: [String: PageList] = [
        "bullet": template { PageList.Level(format: "bullet", text: $0 % 2 == 0 ? "•" : "–", start: 1) },
        "number": template { level in
            let format = ["decimal", "lowerLetter", "lowerRoman"][level % 3]
            return PageList.Level(format: format, text: "%\(level + 1).", start: 1)
        },
        "outline": template { level in
            let numbers = (0...level).map { "%\($0 + 1)" }.joined(separator: ".")
            return PageList.Level(format: "decimal", text: numbers + ".", start: 1)
        },
    ]

    private static func template(_ level: (Int) -> PageList.Level) -> PageList {
        PageList(group: "", levels: (0..<9).map { index in
            var level = level(index)
            level.indent = Double(index + 1) * 36
            level.first = -18
            return level
        })
    }

    /// The number of a list in the file. A new one gets a definition.
    mutating func number(of name: String) -> String {
        if let known = added[name] { return known }
        guard let template = Self.templates[String(name.prefix { $0 != "-" })] else { return name }
        isChanged = true
        let group = Self.free(xml.all("w:abstractNum").map { $0["w:abstractNumId"] })
        let number = Self.free(xml.all("w:num").map { $0["w:numId"] }, from: 1)
        let levels = template.levels.enumerated().map { index, level in
            XMLElement("w:lvl", ["w:ilvl": String(index)], [
                XMLElement("w:start", ["w:val": String(level.start)]),
                XMLElement("w:numFmt", ["w:val": level.format]),
                XMLElement("w:lvlText", ["w:val": level.text]),
                XMLElement("w:lvlJc", ["w:val": "left"]),
                XMLElement("w:pPr", [:], [
                    XMLElement("w:ind", ["w:left": String((index + 1) * 720), "w:hanging": "360"]),
                ]),
            ])
        }
        let definition = XMLElement(
            "w:abstractNum", ["w:abstractNumId": group],
            [XMLElement("w:multiLevelType", ["w:val": "hybridMultilevel"])] + levels
        )
        // All definitions stand in front of all lists.
        let place = xml.children.firstIndex { Self.isOne(of: ["w:num", "w:numIdMacAtCleanup"], $0) }
        xml.children.insert(.element(definition), at: place ?? xml.children.count)
        let list = XMLElement("w:num", ["w:numId": number], [XMLElement("w:abstractNumId", ["w:val": group])])
        let last = xml.children.lastIndex { Self.isOne(of: ["w:num", "w:abstractNum"], $0) }
        xml.children.insert(.element(list), at: last.map { $0 + 1 } ?? xml.children.count)
        added[name] = number
        return number
    }

    private static func isOne(of names: [String], _ node: XMLNode) -> Bool {
        if case .element(let element) = node { names.contains(element.name) } else { false }
    }

    private static func free(_ used: [String?], from first: Int = 0) -> String {
        String(used.compactMap { $0.flatMap(Int.init) }.reduce(first - 1, max) + 1)
    }
}
