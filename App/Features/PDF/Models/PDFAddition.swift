import Foundation
import PDFCore
import StorageCore

/// Another PDF whose pages are added. The copy is there as long as this value is.
struct PDFAddition: Sendable {
    let name: String
    let reader: any PDFFile
    let info: PDFInfo
    let file: PDFVersion.AddedFile
    fileprivate let copy: TemporaryCopy

    /// All of its pages.
    func sources(_ id: PDFSourceID) -> [PDFPlacedPage.Source] { (0..<info.pageCount).map { .file(id, page: $0) } }
}

/// The pages in their new order, and the files that some of them come from.
struct PDFArrangement: Sendable {
    let changes: PDFChanges
    let additions: [PDFSourceID: PDFAddition]

    init(_ changes: PDFChanges, additions: [PDFSourceID: PDFAddition] = [:]) {
        self.changes = changes
        self.additions = additions
    }

    func with(_ changes: PDFChanges) -> PDFArrangement { PDFArrangement(changes, additions: additions) }

    @MainActor
    func version(of stage: PDFStage) -> PDFVersion {
        version(of: stage.source, password: stage.password)
    }

    /// - Parameter title: a name for the first file in the table of contents, when several become one.
    func version(of file: URL, password: String?, title: String? = nil) -> PDFVersion {
        PDFVersion(
            file: file, password: password, changes: changes.withoutCovers, files: additions.mapValues(\.file),
            title: title
        )
    }
}

extension PDFContext {
    /// Opens a copy of another PDF. Asks for the password if it needs one.
    /// - Parameter purpose: whoever may not copy from a file may not take its pages either.
    func addition(
        _ file: URL, for purpose: PDFPurpose = .copying, _ questions: Prompt<PDFQuestion, PDFAnswer>
    ) async throws -> PDFAddition {
        let library = library, tools = services.tools, name = file.lastPathComponent
        let copy = try await jobs.run("Opening \"\(name)\"") { _ in
            try await TemporaryCopy { [try await library.fetch(file, into: $0)] }
        }
        let source = try copy.file()
        var password: String?, isForChanges = false
        while true {
            do {
                let reader = try await tools.open(source, password: password)
                let protection = try await services.protector.protection(of: source, password: password)
                if protection?.allows(purpose) == false { throw PDFError.ownerPasswordRequired }
                return PDFAddition(
                    name: name, reader: reader, info: await reader.info(),
                    file: PDFVersion.AddedFile(url: source, password: password, title: FileName.split(name).stem),
                    copy: copy
                )
            } catch PDFError.passwordRequired, PDFError.wrongPassword {
                password = try await Self.password(for: name, isForChanges, isWrong: password != nil, questions)
            } catch PDFError.ownerPasswordRequired {
                password = try await Self.password(for: name, true, isWrong: isForChanges, questions)
                isForChanges = true
            }
        }
    }

    private static func password(
        for name: String, _ isForChanges: Bool, isWrong: Bool, _ questions: Prompt<PDFQuestion, PDFAnswer>
    ) async throws -> String {
        let question = PDFQuestion.password(file: name, isForChanges: isForChanges, isWrong: isWrong)
        guard case .password(let password) = try await questions.ask(question) else { throw CancellationError() }
        return password
    }
}
