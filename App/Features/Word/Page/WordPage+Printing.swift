/// What `WordPrinter` needs from the page.
extension WordPage {
    /// After this the page can only be printed.
    /// - Returns: the pieces that end a section, by its number. Nil: the last one.
    func print() async throws -> [Int?] {
        let answer = try await call("return JSON.stringify(await window.editor.print())")
        return try decode(answer)
    }

    func showParts(_ first: Int, _ last: Int) async throws {
        let _: Bool? = try await ask("printParts", .number(Double(first)), .number(Double(last)))
    }

    /// In points, like the width.
    func printedHeight(width: Double) async throws -> Double { try await ask("printedHeight", .number(width)) }

    /// - Returns: whether they are shown anywhere.
    func printNumbers(_ number: Int, of count: Int) async throws -> Bool {
        try await ask("printNumbers", .number(Double(number)), .number(Double(count)))
    }
}
