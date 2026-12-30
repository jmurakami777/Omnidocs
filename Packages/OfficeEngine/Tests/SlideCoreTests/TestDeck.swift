import Foundation
import OOXMLCore
@testable import SlideCore

/// A new presentation whose first slide has shapes made by hand.
struct TestDeck {
    static let first = 256

    static func deck(_ shapes: String = "", timing: String = "", layout: Int = 6) throws -> Deck {
        var deck = Deck(.office)
        let slide = deck.addSlide(deck.layouts[layout].id, at: 1)
        deck.deleteSlide(first)
        let names = SlideParts.names.map { "\($0.name)=\"\($0.value)\"" }.joined(separator: " ")
        let extra = try XMLElement(Data("<p:x \(names)>\(shapes)\(timing)</p:x>".utf8))
        deck.changeTree(of: slide) { tree in
            var tree = tree
            tree.children += extra.elements.filter { $0.name != "p:timing" }.map(XMLNode.element)
            return tree
        }
        if let timing = extra.first("p:timing") { deck.slides[0].xml = deck.slides[0].xml.setting(timing) }
        return deck
    }

    static func shape(
        _ id: Int, _ x: Double, _ y: Double, _ width: Double, _ height: Double, look: String = "", text: String = "",
        place: String = ""
    ) -> String {
        """
        <p:sp><p:nvSpPr><p:cNvPr id="\(id)" name="Shape \(id)"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr><p:spPr>\
        <a:xfrm\(place)>\
        <a:off x="\(Length.write(x))" y="\(Length.write(y))"/>\
        <a:ext cx="\(Length.write(width))" cy="\(Length.write(height))"/></a:xfrm>\
        <a:prstGeom prst="rect"><a:avLst/></a:prstGeom>\(look)</p:spPr>\
        <p:txBody><a:bodyPr/><a:lstStyle/>\(text.isEmpty ? "<a:p/>" : text)</p:txBody></p:sp>
        """
    }

    /// Writes the file, opens it again, and keeps a copy for the check with the real PowerPoint.
    static func reopened(_ deck: Deck, sample: String? = nil) throws -> Deck {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "deck.pptx")
        try deck.write(to: file)
        if let sample, let place = ProcessInfo.processInfo.environment["SAMPLE_DIR"] {
            let target = URL(filePath: place).appending(path: "deck-\(sample).pptx")
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.copyItem(at: file, to: target)
        }
        let package = try OfficePackage(file)
        // Everything is read now, because the file goes away.
        return try Deck(Self.loaded(package))
    }

    private static func loaded(_ package: OfficePackage) throws -> OfficePackage {
        var copy = OfficePackage()
        for part in package.names where part.path != "/[Content_Types].xml" {
            guard let data = try package.data(of: part) else { continue }
            copy.set(data, for: part, type: part.fileExtension == "rels" ? nil : package.type(of: part))
        }
        return copy
    }
}
