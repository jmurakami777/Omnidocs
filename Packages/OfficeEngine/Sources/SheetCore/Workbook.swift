import Foundation
import FormulaCore
import OOXMLCore

/// An Excel file, ready to be changed. A copy costs little, because it shares everything that stays the same.
public struct Workbook: Sendable {
    static let namespace = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    static let relationshipNamespace = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    static let type = "application/vnd.openxmlformats-officedocument.spreadsheetml."

    /// A name for cells or a formula.
    public struct Name: Hashable, Sendable {
        public internal(set) var name: String
        /// Without the "=" in front.
        public internal(set) var text: String
        /// Nil: for the whole file. Otherwise the sheet that it belongs to.
        public internal(set) var sheet: Int?
        var attributes: [XMLAttribute]

        /// Excel keeps such names for itself, for example the area that is printed.
        var isInternal: Bool { name.hasPrefix("_xlnm.") }
    }

    public internal(set) var sheets: [Sheet]
    public internal(set) var styles: StyleSheet
    public internal(set) var names: [Name]
    public internal(set) var date1904 = false
    var package: OfficePackage
    var root: XMLElement
    let main: PartName
    var texts: SharedTexts
    /// The sheet that is open when Excel shows the file.
    var active: Int?
    var lastID: Int

    /// The sheets as they are in the file, to write only what has changed.
    var written: [Int: Sheet]
    var writtenNames: [Name]

    public func sheet(_ id: Int) -> Sheet? { sheets.first { $0.id == id } }
    func index(of id: Int) -> Int? { sheets.firstIndex { $0.id == id } }

    /// The sheet to show first.
    public var firstShown: Int {
        let isShown = active.flatMap(sheet)?.visibility == .visible
        return isShown ? active ?? 0 : (sheets.first { $0.visibility == .visible } ?? sheets[0]).id
    }

    /// The number of cells with something in them.
    public var count: Int { sheets.reduce(0) { $0 + $1.grid.count } }

    // MARK: A new file

    /// One empty sheet.
    public init(sheetName: String = "Sheet1", shortDate: String = "dd.mm.yyyy") {
        main = PartName("/xl/workbook.xml")
        package = OfficePackage()
        var document = Relationships(of: nil)
        _ = document.add("officeDocument", to: main)
        package.set(document, of: nil)
        root = XMLElement("workbook", ["xmlns": Self.namespace, "xmlns:r": Self.relationshipNamespace], [
            XMLElement("bookViews", [:], [XMLElement("workbookView")]), XMLElement("sheets"),
        ])
        package.set(root, for: main, type: Self.type + "sheet.main+xml")
        styles = StyleSheet(nil, shortDate: shortDate)
        texts = SharedTexts()
        names = []
        (sheets, written, writtenNames) = ([Sheet(id: 1, name: sheetName)], [:], [])
        (active, lastID) = (1, 1)
    }
}
