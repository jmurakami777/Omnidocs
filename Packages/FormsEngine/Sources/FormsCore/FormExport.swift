import Foundation
import SheetCore

/// Makes a table out of all answers: one row for each person, one column for each question.
public struct FormExport: Sendable {
    /// A file of an answer and the name that the table has for it.
    public struct File: Equatable, Sendable {
        public let name: String
        public let attachment: FormAttachment
    }

    public let table: DataTable
    public let files: [File]

    public init(_ form: Form, _ responses: [FormResponse]) {
        let answered = Set(responses.flatMap(\.answers).map(\.question))
        // What people have answered does not disappear with the question.
        let questions = form.questions + form.removedQuestions.filter { answered.contains($0.id) }
        var files: [File] = [], rows: [[TableValue]] = []
        for (index, response) in responses.enumerated() {
            var row: [TableValue] = [.number(Double(index + 1)), .date(response.date)]
            for (place, question) in questions.enumerated() {
                let answer = response[question.id]
                let own = Self.files(of: answer, prefix: "\(index + 1)-\(place + 1)")
                files += own
                row.append(question.value(answer, files: own))
            }
            rows.append(row)
        }
        var columns = [DataTable.Column("No.", width: 6), DataTable.Column("Sent", width: 17)]
        for (place, question) in questions.enumerated() { columns.append(question.column(number: place + 1)) }
        table = DataTable(name: form.title, columns: columns, rows: rows)
        self.files = files
    }

    private static func files(of answer: FormAnswer, prefix: String) -> [File] {
        answer.files.enumerated().map { number, attachment in
            File(name: "\(prefix)-\(number + 1) \(harmless(attachment.name))", attachment: attachment)
        }
    }

    /// A name from a file of somebody else could lead out of the folder, be too long for one, or be none at all.
    public static func harmless(_ name: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in name.unicodeScalars { scalars.append(isHarmful(scalar) ? "-" : scalar) }
        let name = String(scalars)
        let dot = name.lastIndex(of: ".") ?? name.endIndex
        let ending = (2...12).contains(name[dot...].count) ? String(name[dot...]) : ""
        var stem = "", length = 0
        for character in name.dropLast(ending.count) {
            length += character.utf8.count
            if length > 150 { break }
            stem.append(character)
        }
        let isName = (stem + ending).contains { $0 != "." && !$0.isWhitespace }
        return isName ? stem + ending : "File"
    }

    private static func isHarmful(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "/" || scalar == "\\" || scalar == ":" || scalar.properties.generalCategory == .control
    }
}

extension FormQuestion {
    /// What the question is called where it has no words yet.
    public func title(number: Int) -> String { title.allSatisfy(\.isWhitespace) ? "Question \(number)" : title }

    fileprivate func column(number: Int) -> DataTable.Column {
        let title = title(number: number)
        return DataTable.Column(
            isRemoved ? "\(title) (removed question)" : title, width: kind == .rating ? 12 : isLong ? 48 : 28
        )
    }

    fileprivate func value(_ answer: FormAnswer, files: [FormExport.File]) -> TableValue {
        if answer.isEmpty { return .empty }
        return switch kind {
        case .text, .choice: .text(words(of: answer))
        case .rating: answer.rating.map { .number(Double($0)) } ?? .empty
        case .signature, .file: .text(files.map(\.name).joined(separator: "\n"))
        }
    }

    /// An answer in words. Empty for files, which speak for themselves.
    public func words(of answer: FormAnswer) -> String {
        switch kind {
        case .text: return answer.text
        case .rating: return answer.rating.map { "\($0) of \(steps)" } ?? ""
        case .signature, .file: return ""
        case .choice:
            let chosen = allOptions.filter { answer.options.contains($0.id) }.map(\.title)
            let own = answer.text.allSatisfy(\.isWhitespace) ? [] : [answer.text]
            return (chosen + own).joined(separator: "; ")
        }
    }
}
