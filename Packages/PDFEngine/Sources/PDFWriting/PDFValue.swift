import Foundation

/// A value in the syntax of a PDF file. The recipe for a change consists of these.
indirect enum PDFValue: Hashable, Sendable {
    /// Without the slash, and with "#20" for a space, as `PDFDescription` has it.
    case name(String)
    case text(String)
    /// A path or a password: UTF-8 as it is.
    case bytes(String)
    case number(Double)
    case integer(Int)
    case bool(Bool)
    case array([PDFValue])
    case dictionary([String: PDFValue])

    static func numbers(_ numbers: [Double]) -> PDFValue { .array(numbers.map(PDFValue.number)) }

    var syntax: String {
        switch self {
        case .name(let name): "/" + name
        // Letters outside of English are written as numbers, so nothing can break out of the text.
        case .text(let text): "<FEFF" + text.utf16.map { String(format: "%04X", $0) }.joined() + ">"
        case .bytes(let text): "<" + text.utf8.map { String(format: "%02X", $0) }.joined() + ">"
        case .number(let number): Self.syntax(of: number)
        case .integer(let number): String(number)
        case .bool(let value): value ? "true" : "false"
        case .array(let values): "[" + values.map(\.syntax).joined(separator: " ") + "]"
        case .dictionary(let entries):
            "<<" + entries.sorted { $0.key < $1.key }
                .map { "/\($0.key) \($0.value.syntax)" }.joined(separator: " ") + ">>"
        }
    }

    /// The format knows no exponents, and nobody sees a ten thousandth of a point.
    private static func syntax(of number: Double) -> String {
        guard number.isFinite else { return "0" }
        let text = String(format: "%.4f", min(max(number, -1e9), 1e9))
        let short = text.reversed().drop { $0 == "0" }.drop { $0 == "." }
        return short.isEmpty || short.elementsEqual("-") ? "0" : String(short.reversed())
    }

    /// The letters behind "#20" and the like.
    static func decodedName(_ name: String) -> String {
        var bytes: [UInt8] = [], rest = Substring(name)
        while let letter = rest.first {
            if letter == "#", let byte = UInt8(rest.dropFirst().prefix(2), radix: 16), rest.count > 2 {
                bytes.append(byte)
                rest = rest.dropFirst(3)
            } else {
                bytes += Array(String(letter).utf8)
                rest = rest.dropFirst()
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
