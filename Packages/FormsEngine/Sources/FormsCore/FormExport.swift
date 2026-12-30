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
        var files: [File] = []
        let rows = responses.enumerated().map { index, response in
            [.number(Double(index + 1)), .date(response.date)] + questions.enumerated().map { place, question in
                let answer = response[question.id]
                let own = answer.files.enumerated().map { number, attachment in
                    let name = Self.harmless(attachment.name)
                    return File(name: "\(index + 1)-\(place + 1)-\(number + 1) \(name)", attachment: attachment)
                }
                files += own
                return question.value(answer, files: own)
            }
        }
        let start = [DataTable.Column("No.", width: 6), DataTable.Column("Sent", width: 17)]
        table = DataTable(
            name: form.title, columns: start + questions.enumerated().map { $1.column(number: $0 + 1) }, rows: rows
        )
        self.files = files
    }

    /// A name from a file of somebody else could lead out of the folder, or be too long for one.
    public static func harmless(_ name: String) -> String {
        let name = String(name.map { character in
            let isHarmful = character.unicodeScalars.contains { scalar in
                "/\\:".unicodeScalars.contains(scalar) || scalar.properties.generalCategory == .control
            }
            return isHarmful ? "-" : character
        })
        let dot = name.lastIndex(of: ".") ?? name.endIndex
        let ending = name[dot...].count <= 12 ? String(name[dot...]) : ""
        var length = 0
        return name.dropLast(ending.count).prefix { character in
            length += character.utf8.count
            return length <= 150
        } + ending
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
