import Foundation
import PDFCore

/// Acrobat keeps the format of a field as a line of JavaScript, for example `AFDate_FormatEx("dd.mm.yyyy");`.
/// OmniDocs runs no scripts, but it understands these lines.
struct PDFFieldScript {
    let kind: PDFField.Kind

    /// Nil for every other script.
    init?(_ script: String) {
        if let format = Self.arguments(of: "AFDate_FormatEx", in: script)?.first
            ?? Self.arguments(of: "AFDate_KeystrokeEx", in: script)?.first, !format.isEmpty {
            kind = .date(format: format)
        } else if let number = Self.arguments(of: "AFDate_Format", in: script)?.first.flatMap({ Int($0) }),
                  Self.dates.indices.contains(number) {
            kind = .date(format: Self.dates[number])
        } else if let format = Self.arguments(of: "AFNumber_Format", in: script)
            ?? Self.arguments(of: "AFNumber_Keystroke", in: script) {
            kind = .number(Self.numberFormat(format))
        } else {
            return nil
        }
    }

    /// Decimals, separators, red for less than nothing, currency style, currency, and whether that comes first.
    private static func numberFormat(_ arguments: [String]) -> PDFNumberFormat {
        let separators = [(",", "."), ("", "."), (".", ","), ("", ","), ("\u{2019}", ".")]
        let style = arguments.count > 1 ? Int(arguments[1]) ?? 0 : 0
        let (separator, point) = separators.indices.contains(style) ? separators[style] : separators[0]
        return PDFNumberFormat(
            decimals: arguments.first.flatMap { Int($0) } ?? 0, separator: separator, point: point,
            currency: arguments.count > 4 ? unescaped(arguments[4]) : "", isCurrencyFirst: arguments.last == "true"
        )
    }

    /// JavaScript can write a letter as "\u20ac".
    private static func unescaped(_ text: String) -> String {
        text.replacing(/\\u([0-9A-Fa-f]{4})/) { match in
            UInt32(match.output.1, radix: 16).flatMap(Unicode.Scalar.init).map { String(Character($0)) } ?? ""
        }
    }

    /// What stands between the brackets after the name of the function, without quotation marks.
    private static func arguments(of function: String, in script: String) -> [String]? {
        guard let call = script.range(of: function + "(") else { return nil }
        var arguments = [""], quote: Character?
        for letter in script[call.upperBound...] {
            if let open = quote {
                if letter == open { quote = nil } else { arguments[arguments.count - 1].append(letter) }
            } else if letter == "\"" || letter == "'" {
                quote = letter
            } else if letter == "," {
                arguments.append("")
            } else if letter == ")" {
                return arguments
            } else if !letter.isWhitespace {
                arguments[arguments.count - 1].append(letter)
            }
        }
        return nil
    }

    /// The numbers that Acrobat uses for its ready-made formats.
    private static let dates = [
        "m/d", "m/d/yy", "mm/dd/yy", "mm/yy", "d-mmm", "d-mmm-yy", "dd-mmm-yy", "yy-mm-dd", "mmm-yy", "mmmm-yy",
        "mmm d, yyyy", "mmmm d, yyyy", "m/d/yy h:MM tt", "m/d/yy HH:MM",
    ]
}
