import Foundation
import Testing
import ZIPFoundation
@testable import OOXMLCore

struct OfficePackageTests {
    private static let main = "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"
    private static let styles = "application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }

    /// A small document with a picture.
    private func sample() throws -> URL {
        var package = OfficePackage()
        let document = PartName("/word/document.xml")
        var root = try package.relationships(of: nil), references = try package.relationships(of: document)
        #expect(root.add("officeDocument", to: document) == "rId1")
        #expect(references.add("styles", to: PartName("word/styles.xml")) == "rId1")
        #expect(references.add("image", to: PartName("/word/media/image1.png")) == "rId2")
        #expect(references.add("hyperlink", toLink: "https://example.com/?a=1&b=2") == "rId3")
        #expect(references.add("hyperlink", toLink: "https://example.com/?a=1&b=2") == "rId3")
        package.set(root, of: nil)
        package.set(references, of: document)
        package.set(XMLElement("w:document", [], [.text("Resminama 문서")]), for: document, type: Self.main)
        package.set(XMLElement("w:styles"), for: PartName("/word/styles.xml"), type: Self.styles)
        package.set(Data([1, 2, 3]), for: PartName("/word/media/image1.png"), type: "image/png")
        let url = file("Нота №1.docx")
        try package.write(to: url)
        return url
    }

    private func contents(of url: URL) throws -> [String: Data] {
        let archive = try Archive(url: url, accessMode: .read)
        var contents: [String: Data] = [:]
        for entry in archive { _ = try archive.extract(entry) { contents[entry.path, default: Data()].append($0) } }
        return contents
    }

    @Test func writesAndReads() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let package = try OfficePackage(sample())
        let (name, type) = try package.mainPart()
        #expect(name.path == "/word/document.xml" && type == Self.main)
        #expect(try package.xml(of: name)?.text == "Resminama 문서")
        let references = try package.relationships(of: name)
        #expect(references.first("image")?.part == PartName("/word/media/image1.png"))
        #expect(references.first("image")?.target == "media/image1.png")
        #expect(references["rId3"]?.isExternal == true && references["rId3"]?.part == nil)
        #expect(package.type(of: PartName("/word/media/IMAGE1.PNG")) == "image/png")
        #expect(package.names.map(\.path) == [
            "/_rels/.rels", "/word/_rels/document.xml.rels", "/word/document.xml", "/word/media/image1.png",
            "/word/styles.xml",
        ])
        #expect(try package.data(of: PartName("/nothing")) == nil)
    }

    @Test func leavesOtherPartsAsTheyAre() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try sample(), copy = file("copy.docx"), document = PartName("/word/document.xml")
        var package = try OfficePackage(original)
        package.set(XMLElement("w:document", [], [.text("Täze")]), for: document)
        package.set(XMLElement("w:comments"), for: PartName("/word/comments.xml"), type: "a/comments+xml")
        package.set(Data([4]), for: package.freeName("/word/media/image", "png"), type: "image/png")
        package.remove(PartName("/word/styles.xml"))
        #expect(!package.contains(PartName("/word/styles.xml")) && package.contains(PartName("/word/comments.xml")))
        try package.write(to: copy)

        let before = try contents(of: original), after = try contents(of: copy)
        #expect(Set(after.keys).subtracting(before.keys) == ["word/comments.xml", "word/media/image2.png"])
        #expect(Set(before.keys).subtracting(after.keys) == ["word/styles.xml"])
        let changed = before.keys.filter { after[$0] != nil && after[$0] != before[$0] }
        #expect(Set(changed) == ["word/document.xml", "[Content_Types].xml"])
        let again = try OfficePackage(copy)
        #expect(try again.xml(of: document)?.text == "Täze")
        #expect(again.type(of: PartName("/word/comments.xml")) == "a/comments+xml")
        #expect(again.type(of: PartName("/word/styles.xml")) == "application/xml")
    }

    @Test func changesNothingWithoutChanges() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = try sample(), copy = file("copy.docx")
        try OfficePackage(original).write(to: copy)
        #expect(try Data(contentsOf: original) == Data(contentsOf: copy))
        // An existing file is never replaced.
        #expect(throws: OfficeError.cannotWrite) { try OfficePackage(original).write(to: file("no/folder.docx")) }
    }

    /// A form gets a new part with every answer. That may not change anything else in the file.
    @Test func addsPartsWithoutTouchingOthers() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var package = OfficePackage()
        package.setType("application/json", forEnding: "json")
        package.set(Data("{}".utf8), for: PartName("/form.json"))
        package.set(Data("1".utf8), for: PartName("/answers/1.json"))
        let first = file("first"), second = file("second")
        try package.write(to: first)
        package = try OfficePackage(first)
        package.setType("application/json", forEnding: "json")
        package.set(Data("2".utf8), for: PartName("/answers/2.json"))
        try package.write(to: second)
        #expect(package.type(of: PartName("/answers/2.json")) == "application/json")
        let start = try Data(contentsOf: first), end = try #require(start.range(of: Data("PK\u{1}\u{2}".utf8)))
        #expect(try Data(contentsOf: second).starts(with: start[..<end.lowerBound]))

        let answers = try package.parts { $0.path.hasPrefix("/answers/") }
        #expect(answers == [PartName("/answers/1.json"): Data("1".utf8), PartName("/answers/2.json"): Data("2".utf8)])
        package.remove(PartName("/answers/1.json"))
        #expect(try package.parts { $0.path.hasPrefix("/answers/") }.count == 1)
        #expect(try OfficePackage(second).parts { _ in true }.count == 4)
        #expect(throws: OfficeError.tooLarge) { try OfficePackage(second).parts(limit: 1) { _ in true } }
    }

    @Test func explainsWhatAFileIs() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let old = Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 2000)
        let sign = Data("EncryptedPackage".utf8.flatMap { [$0, 0] })
        for (data, error) in [
            (old, OfficeError.oldFormat), (old + sign, .passwordProtected),
            (old + Data(count: 3 << 20) + sign, .passwordProtected),
            (Data("Salam".utf8), .otherFormat), (Data(), .damaged), (Data("PK\u{3}\u{4}".utf8), .damaged),
        ] {
            let url = file("a.docx")
            try data.write(to: url)
            #expect(throws: error) { try OfficePackage(url) }
            #expect(error.errorDescription?.isEmpty == false)
        }
        #expect(throws: OfficeError.damaged) { try OfficePackage(file("missing.docx")) }
        let zip = file("b.zip")
        let archive = try Archive(url: zip, accessMode: .create)
        try archive.addEntry(with: "a.txt", type: .file, uncompressedSize: Int64(1)) { _, _ in Data([1]) }
        #expect(throws: OfficeError.otherFormat) { try OfficePackage(zip) }
    }

    @Test func refusesTooLargeFiles() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = try sample()
        for limits in [
            OfficePackage.Limits(parts: 3), OfficePackage.Limits(partSize: 20), OfficePackage.Limits(totalSize: 100),
        ] {
            #expect(throws: OfficeError.tooLarge) { try OfficePackage(url, limits: limits) }
        }
    }

    @Test func stopsWhenCancelled() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var package = try OfficePackage(sample())
        package.set(Data([1]), for: PartName("/a.png"))
        let target = file("cancelled.docx"), work = package
        let task = Task {
            while !Task.isCancelled { await Task.yield() }
            try work.write(to: target)
        }
        task.cancel()
        #expect(await task.result.isFailure)
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }

    @Test func namesOfPartsStayInside() {
        let part = PartName("/word/document.xml")
        #expect(part.resolving("../../../etc/passwd").path == "/etc/passwd")
        #expect(part.resolving("./media//a.png").path == "/word/media/a.png")
        #expect(part.resolving("/xl/a.xml").path == "/xl/a.xml")
        #expect(PartName("WORD/Document.XML") == part && part.relationships.path == "/word/_rels/document.xml.rels")
        #expect(part.reference(to: PartName("/customXml/item1.xml")) == "/customXml/item1.xml")
        #expect(PartName("/a").fileExtension.isEmpty && PartName("/").name.isEmpty)
        #expect("\(part)" == part.path && PartName("/a") < PartName("/B"))
    }

    @Test func referencesFollowTheStyleOfTheFile() throws {
        let strict = "http://purl.oclc.org/ooxml/officeDocument/relationships/"
        let xml = XMLElement("Relationships", [:], [
            XMLElement("Relationship", ["Id": "rId2", "Type": strict + "image", "Target": "media/a.png#x"]),
            XMLElement("Relationship", ["Id": "rId9", "Target": "broken"]),
        ])
        var references = Relationships(xml, of: PartName("/ppt/slides/slide1.xml"))
        #expect(references.all.count == 1 && references.first("image")?.part?.path == "/ppt/slides/media/a.png")
        #expect(references.add("chart", to: PartName("/ppt/charts/chart1.xml")) == "rId3")
        #expect(references["rId3"]?.type == strict + "chart" && references["rId3"]?.target == "/ppt/charts/chart1.xml")
        references.remove("rId2")
        #expect(references.all("image").isEmpty)
    }
}

private extension Result {
    var isFailure: Bool { if case .failure = self { true } else { false } }
}
