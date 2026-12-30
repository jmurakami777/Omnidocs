import FormsCore
import Foundation
import SheetCore
import StorageCore

/// What the answers can become.
enum FormExportKind: Hashable, Sendable {
    case excel
    case csv(CSVWriter.Separator)
}

extension FormModel {
    /// Writes the answers as a table next to the form, and their files into a folder beside it.
    func export(as kind: FormExportKind) async {
        guard let form = shown else { return }
        let stem = FileName.split(file.name).stem, folder = file.folder, library = file.library
        await file.attempt {
            let paths = try await file.jobs.run("Exporting the answers") { progress in
                try await library.create(in: folder) { folder in
                    try form.read { try $0.export(as: kind, named: stem, into: folder, progress) }
                }
            }
            guard let table = paths.first?.name else { return }
            let files = paths.dropFirst().first.map { " The files of the answers are in \"\($0.name)\"." } ?? ""
            file.say("The answers are in \"\(table)\", next to the form.\(files)")
        }
    }
}

extension FormFile {
    /// - Returns: the table, and the folder with the files if there are any.
    fileprivate func export(
        as kind: FormExportKind, named name: String, into folder: URL, _ progress: @escaping ProgressHandler
    ) throws -> [URL] {
        let export = FormExport(form, responses)
        let table: URL
        switch kind {
        case .excel:
            table = folder.appendingPathComponent(name + " - answers.xlsx")
            try TableWriter().write([export.table], to: table)
        case .csv(let separator):
            table = folder.appendingPathComponent(name + " - answers.csv")
            try CSVWriter(separator: separator, guardsAgainstFormulas: true).data(export.table).write(to: table)
        }
        if export.files.isEmpty { return [table] }
        let files = folder.appendingPathComponent(name + " - files")
        try FileManager.default.createDirectory(at: files, withIntermediateDirectories: false)
        for (index, item) in export.files.enumerated() {
            try Task.checkCancellation()
            try data(of: item.attachment).write(to: files.appendingPathComponent(item.name))
            progress(Double(index + 1) / Double(export.files.count))
        }
        return [table, files]
    }
}
