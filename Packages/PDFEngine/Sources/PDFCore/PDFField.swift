import Foundation

/// What stands in a field of a form.
public enum PDFFieldValue: Hashable, Sendable {
    case text(String)
    /// The chosen line of a list, the chosen button of a group, or the name of the "on" state of a checkbox.
    /// Nil when nothing is chosen.
    case choice(String?)

    public var isEmpty: Bool {
        switch self {
        case .text(let text): text.allSatisfy(\.isWhitespace)
        case .choice(let choice): choice == nil
        }
    }

    /// The words that the reader of the form sees.
    public var text: String {
        switch self {
        case .text(let text): text
        case .choice(let choice): choice ?? ""
        }
    }
}

/// One field of a form. Several places in the file can show the same field.
public struct PDFField: Identifiable, Hashable, Sendable {
    public struct Option: Hashable, Identifiable, Sendable {
        /// What the file stores.
        public let value: String
        public let title: String

        public var id: String { value }

        public init(value: String, title: String) {
            self.value = value
            self.title = title
        }
    }

    public struct Place: Hashable, Sendable {
        /// Counted from 0.
        public let page: Int
        public let area: PDFArea
        /// Which choice this button stands for. Nil for everything that is no button.
        public let choice: String?

        public init(page: Int, area: PDFArea, choice: String? = nil) {
            self.page = page
            self.area = area
            self.choice = choice
        }
    }

    public enum Kind: Hashable, Sendable {
        case text(isMultiline: Bool, limit: Int?)
        /// The format in the letters of the PDF standard, such as "dd.mm.yyyy".
        case date(format: String)
        case number(decimals: Int)
        case checkbox(on: String)
        case radio([Option])
        case list([Option], canType: Bool)
        /// For a signature with a certificate. OmniDocs shows it, but cannot sign.
        case signature
        /// Starts something that OmniDocs does not run.
        case button
    }

    /// The complete name, which is unique in a file.
    public let name: String
    /// What the author wants people to read. Often empty.
    public let title: String
    public let kind: Kind
    public let places: [Place]
    public let isRequired: Bool
    public let isReadOnly: Bool
    /// As it stands in the file.
    public let value: PDFFieldValue

    public var id: String { name }

    public init(
        name: String, title: String = "", kind: Kind, places: [Place], isRequired: Bool = false,
        isReadOnly: Bool = false, value: PDFFieldValue
    ) {
        self.name = name
        self.title = title
        self.kind = kind
        self.places = places
        self.isRequired = isRequired
        self.isReadOnly = isReadOnly
        self.value = value
    }

    /// The title, or the last part of the name.
    public var label: String {
        if !title.isEmpty { return title }
        return name.split(separator: ".").last.map(String.init) ?? name
    }

    public var canFill: Bool {
        switch kind {
        case .signature, .button: false
        default: !isReadOnly
        }
    }

    /// What is wrong with a value, in words for the user. Nil when it is fine.
    public func problem(with value: PDFFieldValue) -> String? {
        if value.isEmpty { return isRequired ? "This field must be filled in." : nil }
        switch kind {
        case .text(_, let limit?) where value.text.count > limit:
            return "Only \(limit) characters fit here."
        case .date(let format) where PDFDateFormat(format).date(from: value.text) == nil:
            return "Enter a date like \(PDFDateFormat(format).example)."
        case .number where PDFField.number(from: value.text) == nil:
            return "Enter a number."
        case .list(let options, canType: false) where !options.contains { $0.value == value.text }:
            return "Choose a line of the list."
        case .radio(let options) where !options.contains { $0.value == value.text }:
            return "Choose one of the buttons."
        default:
            return nil
        }
    }

    /// With a decimal comma or a decimal point, and with spaces between the thousands.
    public static func number(from text: String) -> Double? {
        let compact = text.filter { !$0.isWhitespace && $0 != "\u{A0}" && $0 != "\u{202F}" }
        if let number = Double(compact.replacing(",", with: ".")), number.isFinite { return number }
        // 1,234.5 and 1.234,5
        guard let last = compact.lastIndex(where: { $0 == "," || $0 == "." }) else { return nil }
        let whole = compact[..<last].filter { $0 != "," && $0 != "." }
        return Double(whole + "." + compact[compact.index(after: last)...]).flatMap { $0.isFinite ? $0 : nil }
    }
}

/// How a form writes a date. The letters are those of Acrobat: d, m and y; H, M and s for the time.
public struct PDFDateFormat: Hashable, Sendable {
    public let pattern: String

    public init(_ pattern: String) {
        self.pattern = pattern
    }

    public func text(for date: Date) -> String { formatter.string(from: date) }

    public func date(from text: String) -> Date? {
        formatter.date(from: text.trimmingCharacters(in: .whitespaces))
    }

    public var example: String { text(for: Date(timeIntervalSince1970: 1_798_588_800)) }

    private var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.isLenient = false
        formatter.dateFormat = foundationPattern
        return formatter
    }

    /// In a date, Acrobat writes "m" for the month and "M" for the minute. Foundation wants the opposite.
    private var foundationPattern: String {
        String(pattern.map { letter in
            switch letter {
            case "m": "M"
            case "M": "m"
            default: letter
            }
        }).replacing("tt", with: "a")
    }
}

/// All fields of a form with what the user has typed.
public struct PDFForm: Equatable, Sendable {
    /// In the order of the pages, from top to bottom.
    public let fields: [PDFField]

    public init(_ fields: [PDFField]) {
        self.fields = fields.sorted { Self.position($0) < Self.position($1) }
    }

    private static func position(_ field: PDFField) -> (Int, Double, Double) {
        // Fields in one line of a form are rarely at exactly the same height.
        guard let place = field.places.first else { return (.max, 0, 0) }
        return (place.page, -(place.area.top / 8).rounded(), place.area.x)
    }

    public func value(of field: PDFField, in changes: PDFChanges) -> PDFFieldValue {
        changes.values[field.name] ?? field.value
    }

    /// What has to be corrected, by the name of the field.
    public func problems(in changes: PDFChanges) -> [String: String] {
        fields.filter(\.canFill).reduce(into: [:]) { problems, field in
            problems[field.name] = field.problem(with: value(of: field, in: changes))
        }
    }

    /// The field at a place on a page, and for a button what it stands for.
    public func field(at point: PDFPoint, page: Int) -> (field: PDFField, place: PDFField.Place)? {
        for field in fields {
            if let place = field.places.first(where: { $0.page == page && $0.area.grown(by: 4).contains(point) }) {
                return (field, place)
            }
        }
        return nil
    }
}
