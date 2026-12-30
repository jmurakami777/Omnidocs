import CQpdf
import Foundation
import PDFCore

public struct PDFChanger: Sendable {
    public init() {}

    /// What can be changed in a file.
    public func contents(of file: URL, password: String?) async throws -> PDFContents {
        try await QpdfWorker().run {
            let password = try QpdfCall.open(file, password).password
            return try Self.contents(of: file, password)
        }
    }

    private static func contents(of file: URL, _ password: String) throws -> PDFContents {
        let objects = try QpdfCall.receive(password) { receiver, context in
            cqpdf_describe(file.path, password, receiver, context)
        }
        return try PDFDescription(objects).contents
    }
}
