import Foundation
@testable import FormulaCore

/// What Excel 16 answers to the same questions.
struct ExcelAnswers: Decodable {
    struct Answer: Decodable {
        let formula: String
        /// Counted from 1. All formulas stand in column J.
        let row: Int
        let value: Scalar?
        let error: String?
        let refused: Bool?
    }

    struct Format: Decodable {
        let format: String
        let texts: [String]?
    }

    enum Scalar: Decodable {
        case number(Double), text(String), bool(Bool), nothing

        init(from decoder: any Decoder) throws {
            let container = try decoder.singleValueContainer()
            if container.decodeNil() {
                self = .nothing
            } else if let bool = try? container.decode(Bool.self) {
                self = .bool(bool)
            } else if let number = try? container.decode(Double.self) {
                self = .number(number)
            } else {
                self = .text(try container.decode(String.self))
            }
        }

        var value: CellValue {
            switch self {
            case .number(let number): .number(number)
            case .text(let text): .text(text)
            case .bool(let bool): .bool(bool)
            case .nothing: .empty
            }
        }
    }

    let data: [String: Scalar]
    let formulas: [String: [Answer]]
    let values: [Scalar]
    let formats: [Format]

    static let all: ExcelAnswers = {
        guard let url = Bundle.module.url(forResource: "excel", withExtension: "json", subdirectory: "Files"),
            let data = try? Data(contentsOf: url), let answers = try? JSONDecoder().decode(Self.self, from: data)
        else { fatalError("The answers of Excel are missing.") }
        return answers
    }()

    /// The sheet that all questions are about.
    static func store() -> TestStore {
        let store = TestStore(["Data"])
        for (name, value) in all.data {
            guard let cell = CellPosition(name) else { continue }
            if case .text(let text) = value.value, text.hasPrefix("=") {
                store.formulas[CellAddress(sheet: 0, cell: cell)] = String(text.dropFirst())
            } else {
                store.setResult(value.value, 0, cell)
            }
        }
        store.calculateAll()
        return store
    }
}
