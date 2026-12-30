import Foundation
import PDFCore

extension PDFForm {
    /// The fields of one page.
    struct Group: Identifiable, Equatable {
        /// Counted from 0.
        let page: Int
        let fields: [PDFField]

        var id: Int { page }
    }

    /// Everything that people see, page by page. A button only starts scripts, which OmniDocs does not run.
    var groups: [Group] {
        let seen = fields.filter { $0.kind != .button && !$0.places.isEmpty }
        return Dictionary(grouping: seen) { $0.places[0].page }.map(Group.init).sorted { $0.page < $1.page }
    }

    var canFill: Bool { groups.contains { $0.fields.contains { $0.canFill || $0.kind == .signature } } }

    /// What is missing or wrong, in one sentence. Nil when the form is complete.
    func summary(of changes: PDFChanges) -> String? {
        let problems = problems(in: changes)
        let isEmpty = { (field: PDFField) in value(of: field, in: changes).isEmpty }
        let missing = fields.filter { problems[$0.name] != nil && isEmpty($0) }.count, wrong = problems.count - missing
        let parts = [
            missing > 0 ? "\(missing) required field\(missing == 1 ? " is" : "s are") empty" : nil,
            wrong > 0 ? "\(wrong) answer\(wrong == 1 ? " does" : "s do") not fit" : nil,
        ].compactMap(\.self)
        return parts.isEmpty ? nil : parts.joined(separator: ", ") + "."
    }
}

extension PDFFieldValue {
    /// The same choice, or without it when it was chosen already.
    func toggling(_ choice: String) -> PDFFieldValue {
        guard case .choices(let choices) = self else { return .choices([choice]) }
        return .choices(choices.contains(choice) ? choices.filter { $0 != choice } : choices + [choice])
    }
}

/// A form knows days, but no time zones. Its dates are meant in Greenwich time.
enum PDFDay {
    static let zone = TimeZone.gmt

    /// The moment at which the clocks in Greenwich show what they show here now.
    static func now(_ moment: Date = .now, in zone: TimeZone = .current) -> Date {
        moment.addingTimeInterval(TimeInterval(zone.secondsFromGMT(for: moment)))
    }
}
