import Foundation
import FormulaCore
import OOXMLCore

extension Workbook {
    /// - Parameters:
    ///   - file: has to stay where it is while the workbook is open.
    ///   - shortDate: how dates look here when the file leaves it to the country.
    public init(_ file: URL, shortDate: String = "dd.mm.yyyy") throws(OfficeError) {
        let package = try OfficePackage(file)
        let (main, type) = try package.mainPart()
        guard type.contains("sheet.main+xml") || type.contains("template.main+xml")
            || type.contains("sheet.macroEnabled.main+xml") || type.contains("template.macroEnabled.main+xml"),
            let root = try package.xml(of: main) else { throw .otherFormat }
        let relationships = try package.relationships(of: main)
        self.main = main
        self.package = package
        self.root = root
        func part(_ kind: String) throws(OfficeError) -> XMLElement? {
            guard let part = relationships.first(kind)?.part else { return nil }
            return try package.xml(of: part)
        }
        styles = StyleSheet(try part("styles"), theme: try part("theme"), shortDate: shortDate)
        if let list = relationships.first("sharedStrings")?.part, let data = try package.data(of: list) {
            texts = try SharedTexts(data)
        } else {
            texts = SharedTexts()
        }
        date1904 = ["1", "true"].contains(root.first("workbookPr")?["date1904"])

        var sheets: [Sheet] = [], room = SheetReader.mostCells
        for (index, entry) in (root.first("sheets")?.all("sheet") ?? []).enumerated() {
            guard let link = entry["r:id"].flatMap({ relationships[$0] }), let part = link.part else { continue }
            sheets.append(try Self.sheet(index + 1, entry, link.kind, part, package, &texts, &room))
        }
        guard !sheets.isEmpty else { throw .damaged }
        self.sheets = sheets
        lastID = sheets.map(\.id).max() ?? 0
        let first = root.at("bookViews", "workbookView")?.whole("activeTab") ?? 0
        active = sheets.contains { $0.id == first + 1 } ? first + 1 : sheets[0].id
        written = Dictionary(uniqueKeysWithValues: sheets.map { ($0.id, $0) })
        names = Self.names(root, sheets)
        writtenNames = names
    }

    private static func sheet(
        _ id: Int, _ entry: XMLElement, _ kind: Substring, _ part: PartName, _ package: OfficePackage,
        _ texts: inout SharedTexts, _ room: inout Int
    ) throws(OfficeError) -> Sheet {
        let attributes = entry.attributes, name = entry["name"] ?? "Sheet\(id)"
        guard kind == "worksheet", let data = try package.data(of: part) else {
            return Sheet(id: id, name: name, kind: .other, part: part, attributes: attributes)
        }
        let (root, grid) = try SheetReader.read(data, texts: &texts, room: &room)
        var sheet = Sheet(id: id, name: name, grid: grid, root: root, part: part, attributes: attributes)
        sheet.visibility = entry["state"].flatMap(Sheet.Visibility.init(rawValue:)) ?? .visible
        sheet.arrays = Self.arrays(in: grid)
        let links = try package.relationships(of: part)
        for link in links.all("pivotTable") {
            guard let part = link.part, let xml = try package.xml(of: part) else { continue }
            if let area = xml.first("location")?["ref"].flatMap({ CellRange($0) }) { sheet.pivots.append(area) }
        }
        for link in links.all("table") {
            guard let part = link.part, let xml = try package.xml(of: part) else { continue }
            if let table = SheetTable(xml, part: part) { sheet.tables.append(table) }
        }
        if let part = links.first("comments")?.part, let xml = try package.xml(of: part) {
            sheet.comments = SheetComment.all(xml)
        }
        return sheet
    }

    private static func arrays(in grid: CellGrid) -> [CellRange] {
        var arrays: [CellRange] = []
        grid.forEachRow { _, row in
            for cell in row.cells {
                guard let formula = cell.formula else { continue }
                let table = formula.attributes.first { $0.name == "ref" }.flatMap { CellRange($0.value) }
                if let area = formula.array ?? table { arrays.append(area) }
            }
        }
        return arrays
    }

    private static func names(_ root: XMLElement, _ sheets: [Sheet]) -> [Name] {
        (root.first("definedNames")?.all("definedName") ?? []).compactMap { element in
            guard let name = element["name"] else { return nil }
            // Files count the sheets from 0 in the order of the list.
            let owner = element.whole("localSheetId").map { $0 + 1 }
            // A name of a sheet that is not there must not become one of the whole workbook.
            if element["localSheetId"] != nil, !sheets.contains(where: { $0.id == owner }) { return nil }
            let others = element.attributes.filter { $0.name != "name" && $0.name != "localSheetId" }
            return Name(name: name, text: element.text, sheet: owner, attributes: others)
        }
    }
}

extension SheetComment {
    static func all(_ xml: XMLElement) -> [CellPosition: SheetComment] {
        let authors = xml.first("authors")?.all("author").map(\.text) ?? []
        var comments: [CellPosition: SheetComment] = [:]
        for comment in xml.first("commentList")?.all("comment") ?? [] {
            guard let cell = comment["ref"].flatMap({ CellPosition($0) }) else { continue }
            let number = comment.whole("authorId") ?? -1
            var text = comment.first("text").map(SharedTexts.text) ?? ""
            // New versions write a note about themselves in front of the words.
            if text.hasPrefix("[Threaded comment]"), let start = text.range(of: "Comment:") {
                text = String(text[start.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            var author = authors.indices.contains(number) ? authors[number] : ""
            if author.hasPrefix("tc=") { author = "" }
            comments[cell] = SheetComment(author: author, text: text)
        }
        return comments
    }
}
