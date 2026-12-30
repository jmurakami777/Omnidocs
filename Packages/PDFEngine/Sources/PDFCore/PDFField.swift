import Foundation

/// What stands in a field of a form.
public enum PDFFieldValue: Hashable, Sendable {
    case text(String)
    /// The chosen lines of a list, the chosen button of a group, or the name of the "on" state of a checkbox.
    case choices([String])

    /// Nil when nothing is chosen.
    public static func choice(_ choice: String?) -> PDFFieldValue { .choices(choice.map { [$0] } ?? []) }

    public var isEmpty: Bool {
        switch self {
        case .text(let text): text.allSatisfy(\.isWhitespace)
        case .choices(let choices): choices.isEmpty
        }
    }

    /// What was typed, or the first choice.
    public var text: String {
        switch self {
        case .text(let text): text
        case .choices(let choices): choices.first ?? ""
        }
    }

    public func isChosen(_ choice: String) -> Bool {
        if case .choices(let choices) = self { choices.contains(choice) } else { false }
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
        public let style: PDFFieldStyle
        /// Whether the file has pictures of the button in both states.
        public let hasLook: Bool
        public let object: PDFObjectID?

        public init(
            page: Int, area: PDFArea, choice: String? = nil, style: PDFFieldStyle = PDFFieldStyle(),
            hasLook: Bool = false, object: PDFObjectID? = nil
        ) {
            self.page = page
            self.area = area
            self.choice = choice
            self.style = style
            self.hasLook = hasLook
            self.object = object
        }
    }

    public enum Kind: Hashable, Sendable {
        case text(isMultiline: Bool, limit: Int?)
        /// The format in the letters of the PDF standard, such as "dd.mm.yyyy".
        case date(format: String)
        case number(PDFNumberFormat)
        case checkbox(on: String)
        case radio([Option])
        /// Either all lines at once, or one line that opens a menu.
        case list([Option], canType: Bool, takesSeveral: Bool = false, isListBox: Bool = false)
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
    /// The author has written a program that fills in the field. OmniDocs does not run it.
    public let isCalculated: Bool
    /// As it stands in the file.
    public let value: PDFFieldValue
    /// Usually one. Some files repeat a field instead of giving it several places.
    public let objects: [PDFObjectID]

    public var id: String { name }

    public init(
        name: String, title: String = "", kind: Kind, places: [Place], isRequired: Bool = false,
        isReadOnly: Bool = false, isCalculated: Bool = false, value: PDFFieldValue, objects: [PDFObjectID] = []
    ) {
        self.name = name
        self.title = title
        self.kind = kind
        self.places = places
        self.isRequired = isRequired
        self.isReadOnly = isReadOnly
        self.isCalculated = isCalculated
        self.value = value
        self.objects = objects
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
        case .number where PDFNumberFormat.number(from: value.text) == nil:
            return "Enter a number."
        case .list(let options, canType: false, _, _) where !options.contains { $0.value == value.text }:
            return "Choose a line of the list."
        case .radio(let options) where !options.contains { $0.value == value.text }:
            return "Choose one of the buttons."
        default:
            return nil
        }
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
        // A finger between two fields means the one that it touches, and not its neighbour.
        for distance in [0.0, 4] {
            for field in fields {
                let place = field.places.first { $0.page == page && $0.area.grown(by: distance).contains(point) }
                if let place { return (field, place) }
            }
        }
        return nil
    }
}
