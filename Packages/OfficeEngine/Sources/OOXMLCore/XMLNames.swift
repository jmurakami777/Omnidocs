/// Gives elements and attributes the prefix that Office itself uses. Other programs may call "w:p" for example
/// "ns0:p", or leave the prefix out.
struct XMLNames {
    /// For each open element that has changed something: what is written in the file, and what we call it.
    private var scopes: [[String: String]] = []
    private var depthOfScopes: [Int] = []
    private var depth = 0

    private var current: [String: String] { scopes.last ?? [:] }

    /// Reads which prefixes an element declares, and renames its attributes.
    mutating func open(_ attributes: inout [XMLAttribute]) {
        depth += 1
        var renamed = current
        if attributes.contains(where: { $0.name.hasPrefix("xmlns") }) {
            attributes = declare(attributes, in: &renamed)
            if renamed != current {
                scopes.append(renamed)
                depthOfScopes.append(depth)
            }
        }
        guard !renamed.isEmpty else { return }
        attributes = attributes.map { attribute in
            guard let colon = attribute.name.firstIndex(of: ":"), !attribute.name.hasPrefix("xmlns"),
                  let usual = renamed[String(attribute.name[..<colon])] else { return attribute }
            let name = attribute.name[attribute.name.index(after: colon)...]
            return XMLAttribute(Self.join(usual, name), attribute.value)
        }
    }

    mutating func close() {
        if depthOfScopes.last == depth {
            depthOfScopes.removeLast()
            scopes.removeLast()
        }
        depth -= 1
    }

    /// The usual name of an element.
    func usual(_ name: String) -> String {
        if current.isEmpty { return name }
        guard let colon = name.firstIndex(of: ":") else {
            return current[""].map { Self.join($0, name[...]) } ?? name
        }
        return current[String(name[..<colon])].map { Self.join($0, name[name.index(after: colon)...]) } ?? name
    }

    private static func join(_ prefix: String, _ name: Substring) -> String {
        prefix.isEmpty ? String(name) : prefix + ":" + name
    }

    private func declare(_ attributes: [XMLAttribute], in renamed: inout [String: String]) -> [XMLAttribute] {
        let written = Set(attributes.map(\.name))
        return attributes.map { attribute in
            guard let prefix = Self.prefix(declaredBy: attribute.name) else { return attribute }
            guard let usual = Self.usualPrefixes[attribute.value], usual != prefix else {
                renamed[prefix] = nil
                return attribute
            }
            // The usual prefix may be taken. An attribute without a prefix belongs to no namespace, so a prefix
            // cannot simply be left out when there are attributes with it. Excel has none.
            let declaration = usual.isEmpty ? "xmlns" : "xmlns:" + usual
            if written.contains(declaration) {
                // Both names mean the same, for example when Word declares it twice.
                let isTheSame = attributes.contains { $0.name == declaration && $0.value == attribute.value }
                renamed[prefix] = isTheSame ? usual : nil
                return attribute
            }
            renamed[prefix] = usual
            return XMLAttribute(declaration, attribute.value)
        }
    }

    private static func prefix(declaredBy name: String) -> String? {
        if name == "xmlns" { return "" }
        return name.hasPrefix("xmlns:") ? String(name.dropFirst(6)) : nil
    }

    /// The transitional names, which everybody uses, and the strict ones.
    private static let usualPrefixes: [String: String] = {
        let office = "http://schemas.openxmlformats.org/", strict = "http://purl.oclc.org/ooxml/"
        let names: [(String, String, String)] = [
            ("wordprocessingml/2006/main", "wordprocessingml/main", "w"),
            ("spreadsheetml/2006/main", "spreadsheetml/main", ""),
            ("presentationml/2006/main", "presentationml/main", "p"),
            ("drawingml/2006/main", "drawingml/main", "a"),
            ("drawingml/2006/wordprocessingDrawing", "drawingml/wordprocessingDrawing", "wp"),
            ("drawingml/2006/spreadsheetDrawing", "drawingml/spreadsheetDrawing", "xdr"),
            ("drawingml/2006/picture", "drawingml/picture", "pic"),
            ("drawingml/2006/chart", "drawingml/chart", "c"),
            ("officeDocument/2006/relationships", "officeDocument/relationships", "r"),
            ("officeDocument/2006/math", "officeDocument/math", "m"),
        ]
        var prefixes = [
            office + "markup-compatibility/2006": "mc",
            office + "package/2006/relationships": "",
            office + "package/2006/content-types": "",
        ]
        for (transitional, other, prefix) in names {
            prefixes[office + transitional] = prefix
            prefixes[strict + other] = prefix
        }
        return prefixes
    }()
}
