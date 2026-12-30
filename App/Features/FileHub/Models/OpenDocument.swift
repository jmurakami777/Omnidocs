import FormsCore
import Foundation
import SheetCore
import SlideCore
import StorageCore
import WordCore

/// A document that covers the window.
@MainActor
enum OpenDocument: Identifiable {
    case pdf(PDFModel)
    case word(WordModel)
    case sheet(SheetModel)
    case slides(SlideModel)
    case form(FormModel)

    nonisolated var id: ObjectIdentifier {
        switch self {
        case .pdf(let model): ObjectIdentifier(model)
        case .word(let model): ObjectIdentifier(model)
        case .sheet(let model): ObjectIdentifier(model)
        case .slides(let model): ObjectIdentifier(model)
        case .form(let model): ObjectIdentifier(model)
        }
    }

    /// Another one after "Save as a copy".
    var path: FilePath {
        switch self {
        case .pdf(let model): model.path
        case .word(let model): model.file.path
        case .sheet(let model): model.file.path
        case .slides(let model): model.file.path
        case .form(let model): model.file.path
        }
    }

    /// Saves all changes. False when the user wants to stay.
    func close() async -> Bool {
        switch self {
        case .pdf(let model): await model.close()
        case .word(let model): await model.file.close()
        case .sheet(let model): await model.close()
        case .slides(let model): await model.file.close()
        case .form(let model): await model.file.close()
        }
    }
}

extension HubModel {
    /// The old format of Word is only shown.
    private static let wordExtensions: Set = ["docx", "docm", "dotx", "dotm"]

    private static let sheetExtensions: Set = ["xlsx", "xlsm", "xltx", "xltm"]

    /// The old format of PowerPoint is only shown.
    private static let slideExtensions: Set = ["pptx", "pptm", "potx", "potm", "ppsx", "ppsm"]

    /// Nil when OmniDocs has no screen of its own for a file.
    func document(for file: FilePath) -> OpenDocument? {
        let fileExtension = FileName.split(file.name).fileExtension.lowercased()
        let folder = folder(around: file) ?? FilePath()
        if FileKind(fileExtension: fileExtension) == .pdf {
            return .pdf(PDFModel(path: file, folder: folder, context: pdf))
        }
        let document = DocumentFile(path: file, folder: folder, library: library, jobs: jobs)
        if Self.wordExtensions.contains(fileExtension) {
            return .word(WordModel(file: document, preferences: word))
        }
        if Self.sheetExtensions.contains(fileExtension) || SheetModel.textExtensions.contains(fileExtension) {
            return .sheet(SheetModel(file: document, measure: office.sheetMeasure))
        }
        if Self.slideExtensions.contains(fileExtension) {
            return .slides(SlideModel(file: document, tools: office.slides))
        }
        if fileExtension == FormFile.fileExtension { return .form(FormModel(file: document)) }
        return nil
    }

    /// Makes an empty Word file and opens it.
    func createWordFile(named name: String, in folder: FilePath) async {
        await createFile(named: name, "docx", in: folder) { try WordFile().write(WordEdits(), to: $0) }
    }

    /// Makes an Excel file with one empty sheet and opens it.
    func createWorkbook(named name: String, in folder: FilePath) async {
        await createFile(named: name, "xlsx", in: folder) { try Workbook().write(to: $0) }
    }

    /// Makes a presentation with one slide for a title and opens it.
    func createPresentation(named name: String, in folder: FilePath) async {
        await createFile(named: name, "pptx", in: folder) { try Deck(Deck.Design.office).write(to: $0) }
    }

    /// Makes a form without questions and opens it.
    func createForm(named name: String, in folder: FilePath) async {
        await createFile(named: name, FormFile.fileExtension, in: folder) { file in
            let title = FileName.split(file.lastPathComponent).stem
            try FormFile(Form(title: title)).write(to: file)
        }
    }

    private func createFile(
        named typed: String, _ fileExtension: String, in folder: FilePath,
        write: @escaping @Sendable (URL) throws -> Void
    ) async {
        await attempt {
            let name = try FileName.validated(FileName.renamed("x." + fileExtension, to: typed))
            let paths = try await library.create(in: folder) { folder in
                let file = folder.appendingPathComponent(name)
                try write(file)
                return [file]
            }
            guard let path = paths.first else { return }
            // The question about the name has to leave first.
            try? await Task.sleep(for: .leaving)
            await openFile(path, isDownloaded: true)
        }
    }
}
