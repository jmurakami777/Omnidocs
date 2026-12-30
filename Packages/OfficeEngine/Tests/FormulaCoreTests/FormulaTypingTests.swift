import Testing
@testable import FormulaCore

struct FormulaTypingTests {
    private func reference(_ name: String, sheet: String? = nil) throws -> CellReference {
        CellReference(try #require(CellRange(name)), sheet: sheet)
    }

    @Test func findsTheCells() {
        let mentions = FormulaTyping.mentions(in: "=SUM(A1:B2)+'Täze ýyl'!$C$3&\"D4\"")
        #expect(mentions.map(\.place) == [5..<10, 12..<27])
        #expect(mentions.map(\.reference.range.name) == ["A1:B2", "C3"] && mentions[1].reference.sheet == "Täze ýyl")
        #expect(FormulaTyping.mentions(in: "A1").isEmpty)
    }

    @Test func pointsToCells() throws {
        let first = try #require(FormulaTyping.point(to: reference("B2"), in: "=1+", at: 3, replacing: nil))
        #expect(first == FormulaTyping.Change(text: "=1+B2", place: 3..<5))
        let second = FormulaTyping.point(to: try reference("B2:B9"), in: first.text, at: 5, replacing: first.place)
        #expect(second?.text == "=1+B2:B9" && second?.place == 3..<8)
        let other = try reference("A1", sheet: "Iki san")
        let middle = FormulaTyping.point(to: other, in: "=SUM(,2)", at: 5, replacing: nil)
        #expect(middle?.text == "=SUM('Iki san'!A1,2)" && middle?.place == 5..<17)
        #expect(FormulaTyping.point(to: try reference("A1"), in: "=", at: 1, replacing: nil)?.text == "=A1")
    }

    @Test(arguments: ["=A1", "=SUM(A1)", "=5", "=\"a", "=5%", "Söz"])
    func isCompleteWhereNoCellsCanStand(_ text: String) throws {
        let cursor = text.utf16.count
        #expect(FormulaTyping.point(to: try reference("B2"), in: text, at: cursor, replacing: nil) == nil)
    }

    @Test func suggestsFunctions() {
        #expect(FormulaTyping.suggestions(for: "=su", at: 3).prefix(4) == ["SUBSTITUTE", "SUBTOTAL", "SUM", "SUMIF"])
        #expect(FormulaTyping.suggestions(for: "=A1+LOG1", at: 8) == ["LOG10"])
        #expect(FormulaTyping.suggestions(for: "su", at: 2).isEmpty)
        #expect(FormulaTyping.suggestions(for: "=\"su", at: 4).isEmpty)
        #expect(FormulaTyping.functions.contains("IF") && FormulaTyping.functions.contains("VLOOKUP"))
    }

    @Test func completesFunctions() {
        #expect(FormulaTyping.complete("SUM", in: "=1+su*2", at: 5).text == "=1+SUM(*2")
        #expect(FormulaTyping.complete("SUM", in: "", at: 0) == FormulaTyping.Change(text: "=SUM(", place: 1..<5))
        #expect(FormulaTyping.closed("=SUM(A1,MAX(\"(\"") == "=SUM(A1,MAX(\"(\"))")
        #expect(FormulaTyping.closed("a(") == "a(")
    }
}
