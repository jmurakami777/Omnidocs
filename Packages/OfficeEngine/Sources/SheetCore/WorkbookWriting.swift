import Foundation
import FormulaCore
import OOXMLCore

extension Workbook {
    private static let order = [
        "fileVersion", "fileSharing", "workbookPr", "workbookProtection", "bookViews", "sheets", "functionGroups",
        "externalReferences", "definedNames", "calcPr", "oleSize", "customWorkbookViews", "pivotCaches",
        "smartTagPr", "smartTagTypes", "webPublishing", "fileRecoveryPr", "webPublishObjects", "extLst",
    ]

    /// - Parameters:
    ///   - file: must not exist yet.
    ///   - isStale: Excel shall calculate everything again, because some values may be old.
    /// - Throws: `OfficeError`, or `CancellationError`.
    public func write(to file: URL, isStale: Bool = false) throws {
        var package = package, links = try package.relationships(of: main), texts = texts
        let kept = Set(sheets.map(\.id))
        for (id, sheet) in written where !kept.contains(id) {
            guard let part = sheet.part else { continue }
            links.all.filter { $0.part == part }.forEach { links.remove($0.id) }
            try Self.remove(part, from: &package)
        }
        var entries: [XMLElement] = [], hasChanges = kept.count != written.count
        var numbers = Set(sheets.compactMap { sheet in sheet.attributes.first { $0.name == "sheetId" }?.value })
        for var sheet in sheets {
            let isNew = written[sheet.id] == nil
            if isNew, sheet.id == active { sheet.changeView { Self.selected($0) } }
            if sheet.part == nil { sheet.part = package.freeName("/xl/worksheets/sheet", "xml") }
            guard let part = sheet.part else { continue }
            if let old = written[sheet.id], old.isSame(as: sheet) {} else if sheet.kind == .cells {
                hasChanges = true
                let data = try SheetWriter.data(of: sheet, texts: &texts)
                package.set(data, for: part, type: Self.type + "worksheet+xml")
            }
            entries.append(entry(sheet, part, &links, &numbers))
        }
        if hasChanges { try refreshCharts(in: &package) }
        if texts.isChanged { save(texts, in: &package, &links) }
        if styles.isChanged || links.first("styles") == nil {
            let part = links.first("styles")?.part ?? PartName("/xl/styles.xml")
            if links.first("styles") == nil { _ = links.add("styles", to: part) }
            package.set(styles.xml, for: part, type: Self.type + "styles+xml")
        }
        if hasChanges || names != writtenNames, let chain = links.first("calcChain") {
            // The order of calculation. Excel makes a new one.
            links.remove(chain.id)
            if let part = chain.part { package.remove(part) }
        }
        package.set(links, of: main)
        package.set(rootForFile(entries, isStale: isStale), for: main)
        try package.write(to: file)
    }

    private static func selected(_ view: XMLElement) -> XMLElement {
        var view = view
        view["tabSelected"] = "1"
        return view
    }

    /// Together with everything that only this sheet uses.
    static func remove(_ part: PartName, from package: inout OfficePackage) throws(OfficeError) {
        let owned: Set<Substring> = ["comments", "vmlDrawing", "table", "drawing", "printerSettings", "threadedComment"]
        for link in try package.relationships(of: part).all where owned.contains(link.kind) {
            guard let part = link.part else { continue }
            for chart in try package.relationships(of: part).all("chart").compactMap(\.part) { package.remove(chart) }
            package.remove(part)
        }
        package.remove(part)
    }

    private func entry(
        _ sheet: Sheet, _ part: PartName, _ links: inout Relationships, _ numbers: inout Set<String>
    ) -> XMLElement {
        var entry = XMLElement("sheet", sheet.attributes)
        entry["name"] = sheet.name
        entry["state"] = sheet.visibility == .visible ? nil : sheet.visibility.rawValue
        if entry["sheetId"] == nil {
            let number = String(FileNumber.next(after: numbers.compactMap { FileNumber.whole($0) }))
            numbers.insert(number)
            entry["sheetId"] = number
        }
        if entry["r:id"] == nil { entry["r:id"] = links.add("worksheet", to: part) }
        return entry
    }

    private func save(_ texts: SharedTexts, in package: inout OfficePackage, _ links: inout Relationships) {
        let known = links.first("sharedStrings")?.part, part = known ?? PartName("/xl/sharedStrings.xml")
        if known == nil { _ = links.add("sharedStrings", to: part) }
        package.set(texts.data, for: part, type: Self.type + "sharedStrings+xml")
    }

    private func rootForFile(_ entries: [XMLElement], isStale: Bool) -> XMLElement {
        var root = root.setting(
            XMLElement("sheets", root.first("sheets")?.attributes ?? [], entries.map(XMLNode.element)),
            order: Self.order
        )
        let order = Dictionary(uniqueKeysWithValues: sheets.enumerated().map { ($1.id, $0) })
        if let place = order[firstShown], let views = root.first("bookViews"), var view = views.first("workbookView") {
            view["activeTab"] = place == 0 ? nil : "\(place)"
            // The first tab in the bar may be gone.
            if written.count != sheets.count { view["firstSheet"] = nil }
            root = root.setting(views.setting(view))
        }
        if names != writtenNames || order != Dictionary(uniqueKeysWithValues: written.keys.map { ($0, $0 - 1) }) {
            let all = names.map { name in
                var element = XMLElement("definedName", [XMLAttribute("name", name.name)] + name.attributes)
                element["localSheetId"] = name.sheet.flatMap { order[$0] }.map { "\($0)" }
                element.children = [.text(name.text)]
                return element
            }
            root = all.isEmpty ? root.removing("definedNames")
                : root.setting(XMLElement("definedNames", [:], all), order: Self.order)
        }
        guard isStale else { return root }
        return root.changing("calcPr", order: Self.order) { old in
            var new = old
            new["fullCalcOnLoad"] = "1"
            return new
        }
    }
}
