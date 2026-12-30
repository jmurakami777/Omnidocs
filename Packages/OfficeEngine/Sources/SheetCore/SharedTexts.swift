import Foundation
import OOXMLCore

/// The list of all texts of a file. Cells only have a number.
struct SharedTexts: Sendable {
    private enum Item: Sendable {
        case plain(String)
        /// Parts with different looks, or with the pronunciation.
        case rich(XMLElement)
    }

    private var items: [Item] = []
    private(set) var texts: [String] = []
    private var places: [String: Int32] = [:]
    private(set) var isChanged = false

    init() {}

    init(_ data: Data) throws(OfficeError) {
        do throws(XMLError) {
            var scanner = XMLScanner(data)
            while let token = try scanner.next() {
                guard case .start("si", let attributes, let isEmpty) = token else { continue }
                guard texts.count < SheetReader.mostCells else { throw XMLError.tooLarge }
                add(isEmpty ? XMLElement("si") : try XMLElement(rest: &scanner, name: "si", attributes))
            }
        } catch {
            throw OfficeError(error)
        }
        isChanged = false
    }

    /// A text with several looks.
    @discardableResult
    mutating func add(_ item: XMLElement) -> Int32 {
        let isPlain = item.elements.allSatisfy { $0.name == "t" }
        let text = Self.text(of: item)
        items.append(isPlain ? .plain(text) : .rich(item))
        texts.append(text)
        isChanged = true
        return Int32(texts.count - 1)
    }

    /// The number of a text without looks of its own. New texts come at the end.
    mutating func number(of text: String) -> Int32 {
        if places.isEmpty {
            for (index, item) in items.enumerated() {
                if case .plain(let text) = item, places[text] == nil { places[text] = Int32(index) }
            }
        }
        // Swift takes two ways to write "é" for the same.
        if let place = places[text], texts[Int(place)].utf8.elementsEqual(text.utf8) { return place }
        items.append(.plain(text))
        texts.append(text)
        isChanged = true
        places[text] = Int32(texts.count - 1)
        return Int32(texts.count - 1)
    }

    /// Without the pronunciation, which stands next to the text.
    static func text(of item: XMLElement) -> String {
        item.elements.reduce(into: "") { text, element in
            if element.name == "t" { text += unescaped(element.text) }
            if element.name == "r" { text += unescaped(element.first("t")?.text ?? "") }
        }
    }

    /// Excel writes signs that XML does not have as "_x0007_".
    static func unescaped(_ text: String) -> String {
        guard text.utf8.contains(0x5F), text.contains("_x") else { return text }
        return text.replacing(/_x([0-9A-Fa-f]{4})_/) { match in
            UInt32(match.1, radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? String(match.0)
        }
    }

    var data: Data {
        var writer = XMLWriter()
        writer.start("sst", [XMLAttribute("xmlns", Workbook.namespace), XMLAttribute("uniqueCount", "\(items.count)")])
        for item in items {
            switch item {
            case .rich(let element): writer.add(element)
            case .plain(let text):
                writer.start("si")
                writer.start("t", [XMLAttribute("xml:space", "preserve")])
                writer.text(TableWriter.escaped(text))
                writer.end("t")
                writer.end("si")
            }
        }
        writer.end("sst")
        return writer.data
    }
}
