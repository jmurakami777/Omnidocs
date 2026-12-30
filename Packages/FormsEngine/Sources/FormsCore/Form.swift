import Foundation

/// A list of questions.
public struct Form: Codable, Equatable, Sendable {
    /// Goes up when an older OmniDocs could misunderstand the file.
    static let newestVersion = 1
    /// More than anybody asks, and few enough for every device.
    public static let mostQuestions = 200, mostOptions = 100

    let version: Int
    public var title: String
    public var explanation: String
    /// Also those that were removed after somebody had answered them.
    public private(set) var allQuestions: [FormQuestion]

    private enum CodingKeys: String, CodingKey {
        case version, title, explanation, allQuestions = "questions"
    }

    public init(title: String = "", explanation: String = "", questions: [FormQuestion] = []) {
        version = Self.newestVersion
        self.title = title
        self.explanation = explanation
        allQuestions = questions
    }

    /// The ones that people see.
    public var questions: [FormQuestion] { allQuestions.filter { !$0.isRemoved } }
    public var removedQuestions: [FormQuestion] { allQuestions.filter(\.isRemoved) }

    public func question(_ id: FormQuestion.ID) -> FormQuestion? { allQuestions.first { $0.id == id } }

    // MARK: Changing

    public mutating func add(_ question: FormQuestion) {
        guard questions.count < Self.mostQuestions else { return }
        allQuestions.append(question)
    }

    /// The kind of a question stays, because the answers belong to it.
    public mutating func change(_ id: FormQuestion.ID, _ change: (inout FormQuestion) -> Void) {
        guard let index = allQuestions.firstIndex(where: { $0.id == id }) else { return }
        change(&allQuestions[index])
    }

    /// - Parameter keepsAnswers: somebody has answered it. Then it stays in the file and in every table.
    public mutating func remove(_ id: FormQuestion.ID, keepsAnswers: Bool) {
        if keepsAnswers {
            change(id) { $0.isRemoved = true }
        } else {
            allQuestions.removeAll { $0.id == id }
        }
    }

    public mutating func restore(_ id: FormQuestion.ID) {
        guard questions.count < Self.mostQuestions else { return }
        change(id) { $0.isRemoved = false }
    }

    /// - Parameter place: among the questions that people see, counted before the move, as SwiftUI does it.
    public mutating func move(_ indices: IndexSet, to place: Int) {
        let visible = questions
        let moved = indices.filter(visible.indices.contains).map { visible[$0] }
        let before = visible.enumerated().filter { $0.offset < place && !indices.contains($0.offset) }.map(\.element)
        let after = visible.enumerated().filter { $0.offset >= place && !indices.contains($0.offset) }.map(\.element)
        allQuestions = before + moved + after + removedQuestions
    }
}

public struct FormQuestion: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case text, choice, rating, signature, file
    }

    public static let steps = 2...10

    public let id: UUID
    public let kind: Kind
    public var title: String
    public var explanation: String
    public var isRequired: Bool
    /// Text: room for several lines.
    public var isLong: Bool
    /// Choice: also those that were removed after somebody had chosen them.
    public private(set) var allOptions: [FormOption]
    public var allowsSeveral: Bool
    /// Choice: people can write an answer of their own.
    public var allowsOther: Bool
    /// Rating: how many stars there are.
    public var steps: Int
    public internal(set) var isRemoved: Bool

    private enum CodingKeys: String, CodingKey {
        case id, kind, title, explanation, isRequired, isLong, allOptions = "options", allowsSeveral, allowsOther
        case steps, isRemoved
    }

    public init(
        _ kind: Kind, title: String = "", explanation: String = "", options: [String] = [], isRequired: Bool = false
    ) {
        id = UUID()
        self.kind = kind
        self.title = title
        self.explanation = explanation
        self.isRequired = isRequired
        isLong = false
        allOptions = options.map { FormOption(title: $0) }
        allowsSeveral = false
        allowsOther = false
        steps = 5
        isRemoved = false
    }

    public var options: [FormOption] { allOptions.filter { !$0.isRemoved } }

    // MARK: Options

    public mutating func addOption(_ title: String = "") {
        guard options.count < Form.mostOptions else { return }
        allOptions.append(FormOption(title: title))
    }

    public mutating func renameOption(_ id: FormOption.ID, to title: String) {
        allOptions = allOptions.map { $0.id == id ? FormOption(id: id, title: title, isRemoved: $0.isRemoved) : $0 }
    }

    /// - Parameter keepsAnswers: somebody has chosen it. Then its name stays in the file.
    public mutating func removeOption(_ id: FormOption.ID, keepsAnswers: Bool) {
        allOptions = allOptions.compactMap { option in
            guard option.id == id else { return option }
            return keepsAnswers ? FormOption(id: id, title: option.title, isRemoved: true) : nil
        }
    }
}

public struct FormOption: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let isRemoved: Bool

    init(id: UUID = UUID(), title: String, isRemoved: Bool = false) {
        self.id = id
        self.title = title
        self.isRemoved = isRemoved
    }
}
