import Foundation
import StorageCore
import WordCore

/// Turns a Word file into other files. The app does it with a page that nobody sees.
@MainActor
protocol WordPrinting: AnyObject, Sendable {
    /// Without its look.
    func text(of file: WordFile) async throws -> String
    func printPDF(of file: WordFile, named title: String, to target: URL, _ progress: ProgressHandler) async throws
}

enum WordExportKind: String, Sendable {
    case pdf, txt
}

extension WordModel {
    /// Writes the text as it is on the screen into a new file next to this one.
    func export(as kind: WordExportKind, with printer: any WordPrinting) async {
        await catchUp()
        guard let write = writer() else { return }
        let name = file.name, stem = FileName.split(name).stem, library = file.library, folder = file.folder
        await file.attempt {
            let paths = try await file.jobs.run("Exporting \"\(name)\"") { progress in
                // Changed sections, headers and pictures count as soon as they are part of a file.
                let copy = try await TemporaryCopy { folder in
                    let url = folder.appendingPathComponent(name)
                    try await write(url)
                    return [url]
                }
                defer { withExtendedLifetime(copy) {} }
                let word = try WordFile(copy.file())
                return try await library.create(in: folder) { folder in
                    let target = folder.appendingPathComponent("\(stem).\(kind.rawValue)")
                    switch kind {
                    case .pdf: try await printer.printPDF(of: word, named: stem, to: target, progress)
                    case .txt: try Data(try await printer.text(of: word).utf8).write(to: target)
                    }
                    return [target]
                }
            }
            if let path = paths.first { file.say("\"\(path.name)\" is ready, next to this file.") }
        }
    }
}
