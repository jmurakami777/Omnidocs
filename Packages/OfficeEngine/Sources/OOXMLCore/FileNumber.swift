/// Numbers as files have them. A damaged file can say anything, and the first sum with a number at the end of all
/// numbers would stop the app.
public enum FileNumber {
    /// More than any number, place or name in a file of Office.
    private static let largestWhole = Int(UInt32.max)
    /// More than any length, also in the smallest unit.
    private static let largestDecimal = 1e14

    public static func whole(_ text: some StringProtocol) -> Int? {
        Int(text).flatMap { (-largestWhole...largestWhole).contains($0) ? $0 : nil }
    }

    /// Not for the values of cells, which can be larger.
    public static func decimal(_ text: some StringProtocol) -> Double? {
        Double(text).flatMap { $0.isFinite && abs($0) <= largestDecimal ? $0 : nil }
    }

    /// The nearest whole number.
    public static func text(_ number: Double) -> String {
        guard number.isFinite else { return "0" }
        return String(Int(min(max(number, -largestDecimal), largestDecimal).rounded()))
    }

    /// For something that needs a number of its own. Numbers from the end of the range do not count, because Office
    /// does not take larger ones.
    public static func next(after used: some Sequence<Int>, from first: Int = 1) -> Int {
        let last = Int(Int32.max) - 1
        return used.reduce(first - 1) { $1 < last ? max($0, $1) : $0 } + 1
    }
}

extension XMLElement {
    /// The number in an attribute.
    public func whole(_ attribute: String) -> Int? { self[attribute].flatMap { FileNumber.whole($0) } }

    public func decimal(_ attribute: String) -> Double? { self[attribute].flatMap { FileNumber.decimal($0) } }
}
