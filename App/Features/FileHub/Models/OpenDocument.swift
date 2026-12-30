import Foundation
import StorageCore
import WordCore

/// A document that covers the window.
@MainActor
enum OpenDocument: Identifiable {
    case pdf(PDFModel)
    case word(WordModel)

    nonisolated var id: ObjectIdentifier {
        switch self {
        case .pdf(let model): ObjectIdentifier(model)
        case .word(let model): ObjectIdentifier(model)
        }
    }

    /// Another one after "Save as a copy".
    var path: FilePath {
        switch self {
        case .pdf(let model): model.path
        case .word(let model): model.file.path
        }
    }

    /// Saves all changes. False when the user wants to stay.
    func close() async -> Bool {
        switch self {
        case .pdf(let model): await model.close()
        case .word(let model): await model.file.close()
        }
    }
}

extension HubModel {
    /// The old format of Word is only shown.
    private static let wordExtensions: Set = ["docx", "docm", "dotx", "dotm"]

    /// Nil when OmniDocs has no screen of its own for a file.
    func document(for file: FilePath) -> OpenDocument? {
        let fileExtension = FileName.split(file.name).fileExtension.lowercased()
        let folder = folder(around: file) ?? FilePath()
        if FileKind(fileExtension: fileExtension) == .pdf {
            return .pdf(PDFModel(path: file, folder: folder, context: pdf))
        }
        if Self.wordExtensions.contains(fileExtension) {
            let file = DocumentFile(path: file, folder: folder, library: library, jobs: jobs)
            return .word(WordModel(file: file, preferences: word))
        }
        return nil
    }

    /// Makes an empty Word file and opens it.
    func createWordFile(named typed: String, in folder: FilePath) async {
        await attempt {
            let name = try FileName.validated(FileName.renamed("x.docx", to: typed))
            let paths = try await library.create(in: folder) { folder in
                let file = folder.appendingPathComponent(name)
                try WordFile().write(WordEdits(), to: file)
                return [file]
            }
            guard let path = paths.first else { return }
            // The question about the name has to leave first.
            try? await Task.sleep(for: .leaving)
            await openFile(path, isDownloaded: true)
        }
    }
}
