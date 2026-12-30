import Foundation

/// Which kind of thing each part is.
struct ContentTypes: Sendable {
    private var defaults: [(ending: String, type: String)]
    private var overrides: [(part: PartName, type: String)]
    private(set) var isChanged = false

    init() {
        defaults = [
            ("rels", "application/vnd.openxmlformats-package.relationships+xml"), ("xml", "application/xml"),
        ]
        overrides = []
    }

    init(_ data: Data) throws(OfficeError) {
        let xml: XMLElement
        do { xml = try XMLElement(data) } catch { throw .damaged }
        guard xml.name == "Types" else { throw .otherFormat }
        defaults = xml.all("Default").compactMap { element in
            guard let ending = element["Extension"], let type = element["ContentType"] else { return nil }
            return (ending.lowercased(), type)
        }
        overrides = xml.all("Override").compactMap { element in
            guard let part = element["PartName"], let type = element["ContentType"] else { return nil }
            return (PartName(part), type)
        }
    }

    func type(of part: PartName) -> String? {
        overrides.first { $0.part == part }?.type ?? defaults.first { $0.ending == part.fileExtension }?.type
    }

    mutating func set(_ type: String, for part: PartName) {
        if self.type(of: part) == type { return }
        isChanged = true
        overrides.removeAll { $0.part == part }
        // One rule for all pictures of a kind, as Office does it.
        if type.hasPrefix("image/"), !defaults.contains(where: { $0.ending == part.fileExtension }) {
            defaults.append((part.fileExtension, type))
        } else {
            overrides.append((part, type))
        }
    }

    /// One rule for all parts with this ending. Then new ones change nothing in the list.
    mutating func set(_ type: String, forEnding ending: String) {
        if defaults.contains(where: { $0.ending == ending && $0.type == type }) { return }
        isChanged = true
        defaults = defaults.filter { $0.ending != ending } + [(ending, type)]
    }

    mutating func remove(_ part: PartName) {
        guard overrides.contains(where: { $0.part == part }) else { return }
        isChanged = true
        overrides.removeAll { $0.part == part }
    }

    var xml: XMLElement {
        XMLElement(
            "Types", ["xmlns": "http://schemas.openxmlformats.org/package/2006/content-types"],
            defaults.map { XMLElement("Default", ["Extension": $0.ending, "ContentType": $0.type]) }
                + overrides.map { XMLElement("Override", ["PartName": $0.part.path, "ContentType": $0.type]) }
        )
    }
}
