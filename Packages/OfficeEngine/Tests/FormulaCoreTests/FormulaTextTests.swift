import Testing
@testable import FormulaCore

struct FormulaTextTests {
    @Test(arguments: [
        "SUM(A1:B$2, 'My ''sheet''!'!C3 )*2%", "IF(A1<>\"a \"\"b\"\"\",#N/A,{1,-2;\"x\",TRUE})",
        "[1]Sheet!A1+Table1[[#All],[a b]]", "Лист1!$A:$C 1:3", "SUM(One:Two!A1)", "'[Kitap 1.xlsx]Sahypa'!B2",
        "A1:INDEX(A:A,3)", "Sheet1!#REF!+#REF!", "\"open", "1E+5+.5",
        "_xlfn.XLOOKUP(A1,B:B,C:C)", "Türk.bahasy*2", "a+\u{301}b", "",
    ]) func everySignIsKept(_ text: String) {
        #expect(FormulaScanner.tokens(of: text).map(\.text).joined() == text)
        #expect(FormulaText.changed(text, in: "One", by: .copied(rows: 0, columns: 0)) == text)
    }

    private static func changed(_ text: String, _ change: ReferenceChange, in sheet: String = "One") -> String {
        FormulaText.changed(text, in: sheet, by: change)
    }

    @Test func copiesMoveWhatIsNotFixed() {
        let change = ReferenceChange.copied(rows: 2, columns: 1)
        #expect(Self.changed("A1+$A1+A$1+$A$1", change) == "B3+$A3+B$1+$A$1")
        #expect(Self.changed("SUM(A:A, 1:2)&\"A1\"", change) == "SUM(B:B, 3:4)&\"A1\"")
        #expect(Self.changed("A1+B5", .copied(rows: -1, columns: 0)) == "#REF!+B4")
    }

    @Test func newRowsMoveReferences() {
        let change = ReferenceChange.inserted(.rows, at: 2, count: 3, sheet: "One")
        #expect(Self.changed("A2+A3+SUM(A1:A9)+B:B", change) == "A2+A6+SUM(A1:A12)+B:B")
        #expect(Self.changed("Two!A3+One!A3", change) == "Two!A3+One!A6")
        #expect(Self.changed("A3+One!A3+'ONE'!$A$3", change, in: "Two") == "A3+One!A6+ONE!$A$6")
    }

    @Test func lostColumnsBecomeErrors() {
        let change = ReferenceChange.deleted(.columns, at: 1, count: 2, sheet: "One")
        #expect(Self.changed("A1+B1+C1+D1", change) == "A1+#REF!+#REF!+B1")
        #expect(Self.changed("SUM(A1:C1)+SUM(B1:D1)+SUM(B1:C5)", change) == "SUM(A1:A1)+SUM(B1:B1)+SUM(#REF!)")
        #expect(FormulaText.changed(CellRange(rows: 0...1, columns: 1...2), in: "One", by: change) == nil)
    }

    @Test func movedCellsTakeTheirReferencesAlong() {
        let cells = CellRange(rows: 0...1, columns: 0...0)
        let change = ReferenceChange.moved(cells, sheet: "One", to: CellPosition(row: 4, column: 2), inSheet: "Two")
        #expect(Self.changed("A1+A3+SUM(A1:A2)+SUM(A1:A3)", change) == "Two!C5+A3+SUM(Two!C5:C6)+SUM(A1:A3)")
        #expect(Self.changed("One!A1", change, in: "Two") == "C5")
    }

    @Test func sheetsGetNewNames() {
        let change = ReferenceChange.renamed(sheet: "one", to: "Ýyl 2027")
        let new = Self.changed("One!A1+Two!A1+A1+One!total", change, in: "Two")
        #expect(new == "'Ýyl 2027'!A1+Two!A1+A1+'Ýyl 2027'!total")
        #expect(Self.changed("One!A1+Two!A1", .removed(sheet: "One"), in: "Two") == "#REF!+Two!A1")
    }

    @Test(arguments: [
        ("Sheet1", "Sheet1"), ("My sheet", "'My sheet'"), ("A1", "'A1'"), ("It's", "'It''s'"), ("Лист", "Лист"),
        ("2027", "'2027'"), ("RC", "'RC'"), ("R1C1", "'R1C1'"), ("Data.old", "Data.old"),
    ]) func quotesNamesOfSheets(_ name: String, _ quoted: String) {
        #expect(CellReference.quoted(name) == quoted)
        #expect(CellReference(quoted + "!B2")?.sheet == name)
    }

    @Test(arguments: [
        ("sum(a1:b2)+sheet2!c$3", "SUM(A1:B2)+sheet2!C$3"), ("if(true,\"a1\",my_name)", "IF(TRUE,\"a1\",my_name)"),
        ("textjoin(\",\",true,A1:A3)", "_xlfn.TEXTJOIN(\",\",TRUE,A1:A3)"), ("Sort(A1:A3)", "_xlfn._xlws.SORT(A1:A3)"),
        ("_xlfn.IFNA(A1,1)", "_xlfn.IFNA(A1,1)"),
    ]) func newFunctionsGetAMark(_ typed: String, _ stored: String) {
        #expect(FormulaText.stored(typed) == stored)
        #expect(!FormulaText.shown(stored).contains("_xl"))
        #expect(FormulaText.stored(FormulaText.shown(stored)) == stored)
    }

    @Test func namesOfColumns() {
        #expect([0, 25, 26, 701, 702, 16_383].map(CellPosition.columnName) == ["A", "Z", "AA", "ZZ", "AAA", "XFD"])
        #expect(CellPosition("XFD1048576") == CellPosition(row: 1_048_575, column: 16_383))
        #expect(CellPosition("XFE1") == nil && CellPosition("A0") == nil && CellPosition("A1048577") == nil)
        #expect(CellRange("B2:A1")?.name == "A1:B2")
        #expect(CellRange("C:D")?.name == "C:D" && CellRange("2:3")?.name == "2:3")
    }

    @Test(arguments: ["1+", "(1", "SUM(1", "A1 B1 +", "{1,2;3}", ")", "1 2", "\"a"])
    func refusesWhatIsNotAFormula(_ text: String) {
        #expect(throws: FormulaProblem.self) { try FormulaParser.formula(text) }
    }
}
