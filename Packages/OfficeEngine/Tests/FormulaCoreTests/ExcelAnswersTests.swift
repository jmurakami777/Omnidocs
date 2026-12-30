import Testing
@testable import FormulaCore

/// The same questions, the same answers.
struct ExcelAnswersTests {
    /// The app does not calculate these, and keeps the value that Excel has saved.
    private static let kept: Set<String> = ["=(A1,A2)", "=TRANSPOSE(A1:A3)"]

    @Test(arguments: ["operators", "math", "conditions", "lookup", "text", "dates"])
    func calculatesLikeExcel(_ group: String) throws {
        let answers = try #require(ExcelAnswers.all.formulas[group]), store = ExcelAnswers.store()
        var wrong: [String] = []
        for answer in answers where answer.refused != true && !Self.kept.contains(answer.formula) {
            let cell = CellPosition(row: answer.row - 1, column: 9)
            let result = store.result(of: String(answer.formula.dropFirst()), at: cell)
            let expected = answer.error.map { CellValue.error(CellError(rawValue: $0) ?? .value) }
                ?? answer.value?.value ?? .empty
            if !Self.isSame(result, expected) { wrong.append("\(answer.formula) is \(result), not \(expected)") }
        }
        #expect(wrong.isEmpty, "\(wrong.count) of \(answers.count):\n\(wrong.joined(separator: "\n"))")
    }

    @Test func showsNumbersLikeExcel() {
        let values = ExcelAnswers.all.values.map(\.value)
        var wrong: [String] = []
        for format in ExcelAnswers.all.formats {
            for (value, expected) in zip(values, format.texts ?? []) {
                let look = NumberFormat(format.format).look(value)
                var text = look?.text ?? "nothing", expected = expected
                if expected.hasPrefix("####") { expected = "nothing" }
                // The width of the cell decides how many signs fill it.
                if look?.fill != nil { (text, expected) = (Self.squeezed(text), Self.squeezed(expected)) }
                guard text != expected else { continue }
                wrong.append("\(format.format) shows \(value) as \"\(text)\", not \"\(expected)\"")
            }
        }
        #expect(wrong.isEmpty, "\(wrong.count):\n\(wrong.joined(separator: "\n"))")
    }

    private static func squeezed(_ text: String) -> String { text.filter { $0 != " " } }

    private static func isSame(_ left: CellValue, _ right: CellValue) -> Bool {
        guard case .number(let one) = left, case .number(let other) = right else { return left == right }
        return one == other || abs(one - other) <= 1e-12 * abs(other)
    }
}
