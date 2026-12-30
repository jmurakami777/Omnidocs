import OOXMLCore

/// Many things in a Word file have a beginning and an end in different places. When the user deletes the text with
/// one of them, the other one is left over.
struct PairCleaner {
    private struct Pair: Hashable {
        let kind: Substring
        let id: String
    }

    private var starts: Set<Pair> = []
    private var ends: Set<Pair> = []
    /// Codes of fields in the order of the file, and those that are no part of a complete field.
    private var codes = 0
    private var open: [[Int]] = []
    private var loose: Set<Int> = []

    /// Removes what is left over. What was left over in the original already is not our business.
    static func cleaned(_ new: XMLElement, original: XMLElement) -> XMLElement {
        var after = PairCleaner(), before = PairCleaner()
        after.look(new)
        after.finish()
        if after.isComplete { return new }
        before.look(original)
        before.finish()
        let known = before.starts.symmetricDifference(before.ends)
        let left = after.starts.symmetricDifference(after.ends).subtracting(known)
        let fields = before.loose.isEmpty ? after.loose : []
        if left.isEmpty, fields.isEmpty { return new }
        var code = 0
        return clean(new, left: left, fields: fields, code: &code)
    }

    private var isComplete: Bool { starts == ends && loose.isEmpty }

    /// The beginning or the end of something with a number. Comments are written by us.
    private static func pair(_ element: XMLElement) -> (Pair, isStart: Bool)? {
        let name = element.name[...], isStart = name.hasSuffix("Start")
        guard isStart || name.hasSuffix("End"), name.hasPrefix("w:"), !name.hasPrefix("w:commentRange"),
              let id = element["w:id"] else { return nil }
        return (Pair(kind: name.dropLast(isStart ? 5 : 3), id: id), isStart)
    }

    private static func isCode(_ element: XMLElement) -> Bool {
        element.name == "w:fldChar" || element.name == "w:instrText"
    }

    private mutating func look(_ element: XMLElement) {
        for child in element.elements {
            if let (pair, isStart) = Self.pair(child) {
                if isStart { starts.insert(pair) } else { ends.insert(pair) }
            } else if Self.isCode(child) {
                add(child)
            } else {
                look(child)
            }
        }
    }

    private mutating func add(_ code: XMLElement) {
        defer { codes += 1 }
        switch code["w:fldCharType"] {
        case "begin": open.append([codes])
        case "end": if open.popLast() == nil { loose.insert(codes) }
        default: if open.isEmpty { loose.insert(codes) } else { open[open.count - 1].append(codes) }
        }
    }

    private mutating func finish() {
        loose.formUnion(open.joined())
        open = []
    }

    private static func clean(
        _ element: XMLElement, left: Set<Pair>, fields: Set<Int>, code: inout Int
    ) -> XMLElement {
        var copy = element
        copy.children = []
        for node in element.children {
            guard case .element(let child) = node else {
                copy.children.append(node)
                continue
            }
            if let (pair, _) = pair(child) {
                if !left.contains(pair) { copy.children.append(node) }
            } else if isCode(child) {
                if !fields.contains(code) { copy.children.append(node) }
                code += 1
            } else {
                let new = clean(child, left: left, fields: fields, code: &code)
                // A run without content has no use.
                let isEmpty = new.name == "w:r" && !new.elements.contains { $0.name != "w:rPr" }
                if !isEmpty || new == child { copy.children.append(.element(new)) }
            }
        }
        return copy
    }
}
