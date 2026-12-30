import Testing
@testable import FormulaCore

struct SheetCalculatorTests {
    @Test func calculatesEverythingBehindAChange() {
        let store = TestStore()
        store.write(["A1": .number(2), "B1": .text("=A1*2"), "C1": .text("=B1+A1"), "D1": .text("=SUM(A1:C1)")])
        #expect([store["B1"], store["C1"], store["D1"]] == [.number(4), .number(6), .number(12)])
        let outcome = store.write(["A1": .number(3)])
        #expect(store["D1"] == .number(18))
        #expect(outcome.changed.count == 3 && outcome.circular.isEmpty)
    }

    @Test func leavesOutWhatHasNotChanged() {
        let store = TestStore()
        store.write(["A1": .number(1), "B1": .text("=A1"), "B2": .text("=A2"), "B3": .text("=SUM(A:A)")])
        let outcome = store.write(["A2": .number(5)])
        #expect(Set(outcome.changed.map(\.cell.name)) == ["B2", "B3"])
    }

    @Test func followsOtherSheetsNamesAndTables() {
        let store = TestStore(["One", "Hasabat 2027"])
        store.names["baha"] = "'Hasabat 2027'!$A$1"
        store.tables["Satuw[Jemi]"] = CellArea(sheet: 1, range: CellRange(CellPosition(row: 0, column: 0)))
        store.write(["A1": .text("='Hasabat 2027'!A1+1"), "A2": .text("=BAHA*2"), "A3": .text("=SUM(Satuw[Jemi])")])
        store.write(["A1": .number(10)], sheet: 1)
        #expect([store["A1"], store["A2"], store["A3"]] == [.number(11), .number(20), .number(10)])
    }

    @Test func aFormulaCanChange() {
        let store = TestStore()
        store.write(["A1": .number(1), "A2": .number(2), "B1": .text("=A1")])
        store.write(["B1": .text("=A2")])
        #expect(store["B1"] == .number(2))
        #expect(store.write(["A1": .number(9)]).changed.isEmpty)
        store.write(["B1": .number(7)])
        #expect(store.write(["A2": .number(9)]).changed.isEmpty)
        #expect(store["B1"] == .number(7))
        #expect(store.calculator.count == 0)
    }

    @Test func aCircleKeepsItsValues() {
        let store = TestStore()
        let outcome = store.write(["A1": .text("=B1+1"), "B1": .text("=A1+1"), "C1": .text("=5*2")])
        #expect(Set(outcome.circular.map(\.cell.name)) == ["A1", "B1"])
        #expect(store["C1"] == .number(10) && store["A1"] == .empty)
        store.write(["B1": .number(1)])
        #expect(store["A1"] == .number(2))
        // Where a cell stands is not what is in it.
        #expect(store.write(["D4": .text("=ROW(D4)")]).circular.isEmpty)
        #expect(store["D4"] == .number(4))
    }

    @Test func whatNobodyKnowsKeepsItsValue() {
        let store = TestStore(), cell = CellPosition(row: 0, column: 1), address = CellAddress(sheet: 0, cell: cell)
        store.write(["A1": .number(1)])
        store.setResult(.number(77), 0, cell)
        #expect(store.calculator.set("CUBEVALUE(A1)", at: address, in: store) == .function("CUBEVALUE"))
        let outcome = store.write(["A1": .number(2), "C1": .text("=B1+1")])
        #expect(store["B1"] == .number(77) && store["C1"] == .number(78))
        #expect(outcome.stale == [address])
        #expect(store.calculator.problem(at: address) == .function("CUBEVALUE"))
        #expect(store.calculator.set("[Book.xlsx]Sheet1!A1", at: address, in: store) == .otherFile)
        #expect(store.calculator.set("SUM(A1:A2)", at: address, isArray: true, in: store) == .array)
    }

    @Test func todayChangesByItself() {
        let store = TestStore()
        store.write(["A1": .text("=TODAY()"), "B1": .text("=A1+1")], now: 46_387.6)
        #expect(store["B1"] == .number(46_388))
        store.write(["Z9": .number(1)], now: 46_388.1)
        #expect(store["B1"] == .number(46_389))
    }

    @Test func hiddenRowsCountForSubtotals() {
        let store = TestStore()
        store.write(["A1": .number(1), "A2": .number(2), "A3": .text("=SUBTOTAL(109,A1:A2)")])
        #expect(store["A3"] == .number(3))
        store.hiddenRows = [1]
        _ = store.calculator.calculate(after: [], hidesOtherRows: true, in: store, now: 1)
        #expect(store["A3"] == .number(1))
    }

    /// 100,000 formulas, each of which needs the one above it.
    @Test(.timeLimit(.minutes(2))) func longChainsNeedNoStack() {
        let store = TestStore(), count = 100_000
        store.write(["A1": .number(1)])
        for row in 1..<count {
            let address = CellAddress(sheet: 0, cell: CellPosition(row: row, column: 0))
            store.calculator.set("A\(row)+1", at: address, in: store)
        }
        let clock = ContinuousClock(), first = CellAddress(sheet: 0, cell: CellPosition(row: 0, column: 0))
        let time = clock.measure { _ = store.calculator.calculate(after: [first], in: store, now: 1) }
        #expect(store["A\(count)"] == .number(Double(count)))
        print("100,000 formulas in a chain: \(time)")
    }

    @Test func findsEveryAreaAndNoOther() {
        var index = InputIndex(), generator = SystemRandomNumberGenerator()
        var areas: [CellArea] = []
        for number in 0..<300 {
            let first = CellPosition(row: .random(in: 0..<90, using: &generator), column: .random(in: 0..<30, using: &generator))
            let last = CellPosition(row: .random(in: 0..<90, using: &generator), column: .random(in: 0..<30, using: &generator))
            areas.append(CellArea(sheet: number % 2, range: CellRange(first, last)))
            index.add(Int32(number), [areas[number]])
        }
        for number in 0..<100 { index.remove(Int32(number), [areas[number]]) }
        for row in stride(from: 0, to: 90, by: 7) {
            let cell = CellPosition(row: row, column: row % 30)
            var found: Set<Int> = []
            index.forEach(1, cell) { found.insert(Int($0)) }
            let expected = (100..<300).filter { areas[$0].sheet == 1 && areas[$0].range.contains(cell) }
            #expect(found.isSuperset(of: expected))
            #expect(found.allSatisfy { $0 >= 100 && areas[$0].sheet == 1 })
        }
    }
}
