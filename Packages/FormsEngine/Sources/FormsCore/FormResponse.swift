import Foundation

/// What one person has answered.
public struct FormResponse: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public private(set) var answers: [FormAnswer]

    public init(id: UUID = UUID(), date: Date = .now, answers: [FormAnswer] = []) {
        self.id = id
        self.date = date
        self.answers = answers.filter { !$0.isEmpty }
    }

    /// An empty one when there is none.
    public subscript(question: FormQuestion.ID) -> FormAnswer {
        get { answers.first { $0.question == question } ?? FormAnswer(question) }
        set {
            let index = answers.firstIndex { $0.question == question } ?? answers.endIndex
            answers.replaceSubrange(index..<min(index + 1, answers.endIndex), with: newValue.isEmpty ? [] : [newValue])
        }
    }

    public var files: [FormAttachment] { answers.flatMap(\.files) }
}

/// The answer to one question. Which part of it counts depends on the kind of the question.
public struct FormAnswer: Codable, Equatable, Sendable {
    public let question: UUID
    /// The words, or the own answer to a choice.
    public var text = ""
    public var options: [UUID] = []
    public var rating: Int?
    /// Signatures, too.
    public var files: [FormAttachment] = []

    public init(_ question: UUID) {
        self.question = question
    }

    public var isEmpty: Bool {
        options.isEmpty && rating == nil && files.isEmpty && text.allSatisfy(\.isWhitespace)
    }
}

/// A file that belongs to an answer. The content lies in the file of the form.
public struct FormAttachment: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    /// What the file was called. Never a path.
    public let name: String
    public let size: Int

    public init(id: UUID = UUID(), name: String, size: Int) {
        self.id = id
        self.name = name
        self.size = size
    }
}

// MARK: Rules

public enum FormProblem: Equatable, Sendable {
    case missing
    case tooLong(limit: Int)
    case tooManyFiles(limit: Int)
}

extension FormProblem {
    public var text: String {
        switch self {
        case .missing: "Please answer this question."
        case .tooLong(let limit): "This answer has more than \(limit.formatted()) characters."
        case .tooManyFiles(let limit): "This answer has more than \(limit) files."
        }
    }
}

extension Form {
    public static let longestAnswer = 10_000, mostFiles = 10, largestFile = 50 << 20

    /// What is wrong with the answers. Empty when they can be sent.
    public func problems(in response: FormResponse) -> [FormQuestion.ID: FormProblem] {
        questions.reduce(into: [:]) { problems, question in
            problems[question.id] = question.problem(with: response[question.id])
        }
    }
}

extension FormQuestion {
    fileprivate func problem(with answer: FormAnswer) -> FormProblem? {
        if answer.text.count > Form.longestAnswer { return .tooLong(limit: Form.longestAnswer) }
        if answer.files.count > Form.mostFiles { return .tooManyFiles(limit: Form.mostFiles) }
        return isRequired && !isAnswered(by: answer) ? .missing : nil
    }

    private func isAnswered(by answer: FormAnswer) -> Bool {
        let hasText = !answer.text.allSatisfy(\.isWhitespace)
        return switch kind {
        case .text: hasText
        case .choice: options.contains { answer.options.contains($0.id) } || allowsOther && hasText
        case .rating: answer.rating != nil
        case .signature, .file: !answer.files.isEmpty
        }
    }
}
