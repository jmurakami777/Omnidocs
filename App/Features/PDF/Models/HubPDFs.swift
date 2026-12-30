import Foundation
import PDFCore
import StorageCore

/// The PDF files that are going to be one, in this order.
struct PDFMergeDraft: Equatable, Sendable {
    var name: String
    var items: [FileItem]

    /// Nil when there is nothing to merge.
    init?(_ items: [FileItem]) {
        guard items.count > 1, let first = items.first, items.allSatisfy({ !$0.isFolder && $0.kind == .pdf })
        else { return nil }
        self.items = items
        name = "\(FileName.split(first.name).stem) and \(items.count - 1) more"
    }

    var fileName: String {
        let typed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty || typed.lowercased().hasSuffix(".pdf") ? typed : typed + ".pdf"
    }

    /// What has to be corrected first.
    var problem: String? {
        do {
            _ = try FileName.validated(fileName)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}

extension HubModel {
    /// Makes one PDF from several, next to the first of them. It gets the passwords and rights of the first.
    func merge(_ draft: PDFMergeDraft) async {
        guard let first = draft.items.first else { return }
        let folder = folder(around: first.path) ?? FilePath(), name = draft.fileName
        await attempt {
            var files: [PDFAddition] = []
            for item in draft.items {
                files.append(try await pdf.addition(
                    try await library.url(for: item.path), for: files.isEmpty ? .arranging : .copying, pdfQuestions
                ))
            }
            let (paths, losses) = try await write(files, named: name, to: folder)
            if let path = paths.first { notice = Notice(message: "\"\(path.name)\" is ready", folder: folder) }
            guard !losses.isEmpty else { return }
            let messages = PDFLoss.allCases.filter(losses.contains).map(\.message)
            problem = Problem(title: "Not everything was taken over", message: messages.joined(separator: "\n\n"))
        }
    }

    private func write(
        _ files: [PDFAddition], named name: String, to folder: FilePath
    ) async throws -> (paths: [FilePath], losses: Set<PDFLoss>) {
        let base = files[0]
        let additions = files.dropFirst().map { (id: PDFSourceID(), file: $0) }
        let changes = additions.reduce(PDFChanges(pageCount: base.info.pageCount)) { changes, addition in
            changes.inserting(addition.file.sources(addition.id), at: changes.pages.count)
        }
        let arrangement = PDFArrangement(
            changes, additions: Dictionary(additions.map { ($0.id, $0.file) }) { $1 }
        )
        let version = arrangement.version(of: base.file.url, password: base.file.password, title: base.file.title)
        let library = library, services = pdf.services
        return try await jobs.run("Merging \(files.count) files") { progress in
            // The copies have to be there until everything is written.
            defer { withExtendedLifetime(files) {} }
            let (copy, losses) = try await services.files([(name, version)], progress: progress)
            return (try await library.create(in: folder) { [try copy.file().copied(into: $0)] }, losses)
        }
    }
}
