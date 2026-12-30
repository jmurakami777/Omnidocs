import Foundation
import OOXMLCore

public enum FormError: Error, Equatable, Sendable {
    /// Made with a later version of OmniDocs.
    case tooNew
    case damaged
    /// A file for an answer is too large.
    case fileTooLarge(String)
    case tooManyAnswers
    case missingFile(String)
}

extension FormError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .tooNew: "This form was made with a newer version of OmniDocs."
        case .damaged: "This form is damaged."
        case .fileTooLarge(let name):
            "\"\(name)\" is too large. A file can have up to \(Form.largestFile.formatted(.byteCount(style: .file)))."
        case .tooManyAnswers: "This form has as many answers as it can hold. Make a copy of it for more."
        case .missingFile(let name): "\"\(name)\" is missing in this form."
        }
    }
}

/// A form with all its answers and their files. Everything is in one file, so that it can be moved, sent and thrown
/// away like any other.
///
/// Each answer is a part of its own. A new one is only added at the end of the archive.
public struct FormFile: Sendable {
    public static let fileExtension = "omniform"
    public static let mostResponses = 20_000

    private static let definition = PartName("/form.json")
    private static let answers = "/answers/", files = "/files/"
    /// In bytes. Far more than people can write, so only a file that somebody has manipulated reaches this.
    private static let largestForm = 16 << 20, largestText = 256 << 20
    private static let limits = OfficePackage.Limits(parts: 100_000, partSize: 100 << 20, totalSize: 8 << 30)

    private var package: OfficePackage
    public private(set) var form: Form
    /// The oldest one first.
    public private(set) var responses: [FormResponse]

    public init(_ form: Form) {
        package = OfficePackage()
        // Without these the list of types would change with every answer.
        package.setType("application/json", forEnding: "json")
        package.setType("application/octet-stream", forEnding: "bin")
        self.form = form
        responses = []
    }

    /// The file must stay where it is, because the files of the answers are read when they are needed.
    public init(_ url: URL) throws {
        package = try OfficePackage(url, limits: Self.limits)
        guard let data = try package.data(of: Self.definition) else { throw OfficeError.otherFormat }
        guard data.count <= Self.largestForm else { throw OfficeError.tooLarge }
        form = try Self.form(data)
        let parts = try package.parts(limit: Self.largestText) { $0.path.hasPrefix(Self.answers) }
        guard parts.count <= Self.mostResponses else { throw OfficeError.tooLarge }
        responses = try parts.map { name, data in
            let response = try Self.decode(FormResponse.self, data)
            guard Self.part(response) == name else { throw FormError.damaged }
            return response
        }
        // The same order every time, also for answers of the same second.
        .sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }

    private struct Version: Decodable { let version: Int }

    private static func form(_ data: Data) throws -> Form {
        guard try decode(Version.self, data).version <= Form.newestVersion else { throw FormError.tooNew }
        let form = try decode(Form.self, data)
        let options = form.allQuestions.map(\.allOptions)
        // Removed ones count, too, but there can be more of them.
        guard form.questions.count <= Form.mostQuestions, form.allQuestions.count <= 10 * Form.mostQuestions,
              options.allSatisfy({ $0.count <= 10 * Form.mostOptions }),
              Set(form.allQuestions.map(\.id)).count == form.allQuestions.count,
              Set(options.joined().map(\.id)).count == options.joined().count,
              form.allQuestions.allSatisfy({ FormQuestion.steps.contains($0.steps) }) else { throw FormError.damaged }
        return form
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, _ data: Data) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do { return try decoder.decode(type, from: data) } catch { throw FormError.damaged }
    }

    private static func encode(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    private static func part(_ response: FormResponse) -> PartName { PartName("\(answers)\(response.id).json") }
    private static func part(_ file: FormAttachment) -> PartName { PartName("\(files)\(file.id).bin") }

    // MARK: Changing

    public func with(_ form: Form) -> FormFile {
        var file = self
        file.form = form
        return file
    }

    /// - Parameter contents: the files of this response.
    public func adding(_ response: FormResponse, files contents: [FormAttachment.ID: Data]) throws -> FormFile {
        guard responses.count < Self.mostResponses else { throw FormError.tooManyAnswers }
        // The date is written without parts of a second.
        let date = Date(timeIntervalSince1970: response.date.timeIntervalSince1970.rounded(.down))
        let response = FormResponse(id: response.id, date: date, answers: response.answers)
        var file = self
        for attachment in response.files {
            guard let data = contents[attachment.id] else { throw FormError.missingFile(attachment.name) }
            guard data.count <= Form.largestFile else { throw FormError.fileTooLarge(attachment.name) }
            file.package.set(data, for: Self.part(attachment))
        }
        file.package.set(try Self.encode(response), for: Self.part(response))
        file.responses.append(response)
        return file
    }

    /// Also removes the files of the answers.
    public func removing(_ ids: Set<FormResponse.ID>) -> FormFile {
        var file = self
        for response in responses where ids.contains(response.id) {
            file.package.remove(Self.part(response))
            for attachment in response.files { file.package.remove(Self.part(attachment)) }
        }
        file.responses.removeAll { ids.contains($0.id) }
        return file
    }

    public func data(of attachment: FormAttachment) throws -> Data {
        guard let data = try package.data(of: Self.part(attachment)) else {
            throw FormError.missingFile(attachment.name)
        }
        return data
    }

    /// Whether somebody has answered this question.
    public func hasAnswers(to question: FormQuestion.ID) -> Bool {
        responses.contains { !$0[question].isEmpty }
    }

    public func hasAnswers(with option: FormOption.ID) -> Bool {
        responses.contains { $0.answers.contains { $0.options.contains(option) } }
    }

    // MARK: Writing

    /// `target` must not exist yet.
    /// - Returns: the same form, which now lives in the new file.
    @discardableResult
    public func write(to target: URL) throws -> FormFile {
        var package = package
        let definition = try Self.encode(form)
        // Changing a part means writing all others anew.
        if try package.data(of: Self.definition) != definition { package.set(definition, for: Self.definition) }
        try package.write(to: target)
        var file = self
        file.package = try OfficePackage(target, limits: Self.limits)
        return file
    }
}
