import Foundation

/// What a cell shows, apart from its format.
public enum CellValue: Hashable, Sendable {
    case empty
    case number(Double)
    case text(String)
    case bool(Bool)
    case error(CellError)
}

/// The errors of Excel, as it writes them.
public enum CellError: String, Error, CaseIterable, Sendable {
    case null = "#NULL!"
    case division = "#DIV/0!"
    case value = "#VALUE!"
    case reference = "#REF!"
    case name = "#NAME?"
    case number = "#NUM!"
    case missing = "#N/A"
    case waiting = "#GETTING_DATA"
    case spill = "#SPILL!"
    case calculation = "#CALC!"

    /// The number that `ERROR.TYPE` gives.
    var type: Double? {
        switch self {
        case .null: 1
        case .division: 2
        case .value: 3
        case .reference: 4
        case .name: 5
        case .number: 6
        case .missing: 7
        case .waiting: 8
        case .spill: 9
        case .calculation: 14
        }
    }
}

extension CellValue {
    /// As it appears inside of other texts, without a format.
    public var text: String {
        switch self {
        case .empty: ""
        case .number(let number): NumberText.general(number)
        case .text(let text): text
        case .bool(let bool): bool ? "TRUE" : "FALSE"
        case .error(let error): error.rawValue
        }
    }

    public var isEmpty: Bool { self == .empty }

    /// The order of Excel: numbers, texts, FALSE, TRUE. Nil: errors have none.
    package func compared(to other: CellValue) -> Int? {
        switch (self, other) {
        case (.error, _), (_, .error): nil
        case (.empty, .empty): 0
        case (.empty, .number): CellValue.number(0).compared(to: other)
        case (.empty, .text): CellValue.text("").compared(to: other)
        case (.empty, .bool): CellValue.bool(false).compared(to: other)
        case (_, .empty): other.compared(to: self).map { -$0 }
        case (.number(let left), .number(let right)): Self.order(left, right)
        case (.text(let left), .text(let right)): Self.order(left, right)
        case (.bool(let left), .bool(let right)): left == right ? 0 : left ? 1 : -1
        case (.number, _), (.text, .bool): -1
        case (.text, _), (.bool, _): 1
        }
    }

    /// Excel only looks at 15 digits.
    private static func order(_ left: Double, _ right: Double) -> Int {
        if left == right { return 0 }
        let difference = left - right
        if abs(difference) < max(abs(left), abs(right)) * 1e-14, left.rounded15 == right.rounded15 { return 0 }
        return difference < 0 ? -1 : 1
    }

    private static func order(_ left: String, _ right: String) -> Int {
        let left = left.folded, right = right.folded
        if left == right { return 0 }
        // Letters with marks stand next to those without.
        let first = left.withoutMarks, second = right.withoutMarks
        if first != second { return first < second ? -1 : 1 }
        return left < right ? -1 : 1
    }
}

extension String {
    /// Excel makes no difference between small and capital letters.
    package var folded: String {
        utf8.allSatisfy { $0 < 128 && !(65...90).contains($0) } ? self : lowercased()
    }

    fileprivate var withoutMarks: String {
        if utf8.allSatisfy({ $0 < 128 }) { return self }
        var plain = UnicodeScalarView()
        for scalar in decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            plain.append(scalar)
        }
        return String(plain)
    }
}
