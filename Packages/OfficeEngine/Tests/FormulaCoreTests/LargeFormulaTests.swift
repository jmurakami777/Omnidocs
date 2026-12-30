import Testing
@testable import FormulaCore

/// Formulas that nobody writes by hand, but that a file can have.
struct LargeFormulaTests {
    private func result(_ text: String) -> CellValue {
        TestStore().result(of: text, at: CellPosition(row: 0, column: 0))
    }

    @Test func calculatesLongSums() {
        #expect(result((1...900).map(String.init).joined(separator: "+")) == .number(405_450))
        #expect(result("100-1-2*3-4/2^1") == .number(91))
        #expect(result("\"a\"&\"b\"&1+1") == .text("ab2"))
    }

    @Test func refusesWhatIsTooDeep() {
        for text in [
            String(repeating: "-", count: 100_000) + "1", "1" + String(repeating: "%", count: 5_000),
            String(repeating: "(", count: 5_000) + "1" + String(repeating: ")", count: 5_000),
            "1" + String(repeating: "+1", count: 5_000), "A1" + String(repeating: ":A1", count: 2_000),
            "A1" + String(repeating: " A1", count: 2_000),
        ] {
            #expect(throws: FormulaProblem.notUnderstood) { try FormulaParser.formula(text) }
        }
        #expect(result("--1") == .number(1) && result("50%%") == .number(0.005))
    }

    @Test func knowsAllCellsOfALongSum() {
        let store = TestStore()
        store.write(["A1": .number(1), "A2": .number(2), "A3": .number(3), "B1": .text("=A1+A2*A3-A1")])
        #expect(store["B1"] == .number(6))
        store.write(["A3": .number(4)])
        #expect(store["B1"] == .number(8))
    }

    @Test func tablesAndTextsHaveALimit() {
        let store = TestStore()
        store.write(["A1": .number(1), "XFD1": .number(1), "A1048576": .number(1), "B2": .text("=SUMPRODUCT(A:A*1:1)")])
        #expect(store["B2"] == .error(.number))
        #expect(result("REPT(\"ab\",9223372036854775000)") == .error(.value))
        #expect(result("REPT(\"\",2000000000)") == .error(.value))
    }
}
