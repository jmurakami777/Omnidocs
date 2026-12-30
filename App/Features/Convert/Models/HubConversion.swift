import Foundation
import PDFCore
import SheetCore
import SlideCore
import StorageCore
import TextCore
import WordCore

/// Turns files into other formats, one after the other. The new ones are saved next to the old ones.
extension HubModel {
    func convert(_ draft: ConversionDraft) async {
        let groups = draft.groups
        var ready: [FilePath] = [], problems: [String] = []
        for (index, group) in groups.enumerated() {
            guard let first = group.first else { continue }
            let title = groups.count > 1
                ? "Converting \(index + 1) of \(groups.count): \"\(first.name)\"" : "Converting \"\(first.name)\""
            do {
                ready += try await convert(group, draft, title)
            } catch is CancellationError {
                // Whoever stops one of them does not want the others either.
                break
            } catch {
                problems.append("\(first.name): \(error.localizedDescription)")
            }
        }
        if let path = ready.first {
            let message = ready.count == 1 ? "\"\(path.name)\" is ready" : "\(ready.count) new files are ready"
            notice = Notice(message: message, folder: path.parent ?? FilePath())
        }
        if !problems.isEmpty {
            problem = Problem(title: "Not everything could be converted", message: problems.joined(separator: "\n\n"))
        }
    }

    private func convert(_ items: [FileItem], _ draft: ConversionDraft, _ title: String) async throws -> [FilePath] {
        let first = items[0], folder = folder(around: first.path) ?? FilePath(), library = library
        let stem = FileName.split(first.name).stem
        if first.kind == .pdf { return try await convertPDF(first, draft, title, stem, to: folder) }
        let tools = office, urls = items.map(\.path)
        return try await jobs.run(title) { progress in
            // The files can change or go away while the work goes on.
            let copy = try await TemporaryCopy { folder in
                var copies: [URL] = []
                for (index, path) in urls.enumerated() {
                    // Pictures from several folders can have the same name.
                    let place = folder.appendingPathComponent(String(index), isDirectory: true)
                    try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
                    copies.append(try await library.fetch(try await library.url(for: path), into: place))
                }
                return copies
            }
            defer { withExtendedLifetime(copy) {} }
            return try await library.create(in: folder) { folder in
                try await Self.write(copy.items, first.kind, draft, stem, into: folder, tools, progress)
            }
        }
    }

    private nonisolated static func write(
        _ files: [URL], _ kind: FileKind, _ draft: ConversionDraft, _ stem: String, into folder: URL,
        _ tools: OfficeTools, _ progress: @escaping ProgressHandler
    ) async throws -> [URL] {
        let target = folder.appendingPathComponent("\(stem).\(draft.target.rawValue)")
        switch kind {
        case .image: try await tools.printPictures(files, stem, target, progress)
        case .slides: try await tools.slides.printPDF(try Deck(files[0]), stem, target, progress)
        case .word:
            let word = try WordFile(files[0]), printer = await tools.word()
            if draft.target == .txt {
                try Data(try await printer.text(of: word).utf8).write(to: target)
            } else {
                try await printer.printPDF(of: word, named: stem, to: target, progress)
            }
        default: return try await writeTable(files[0], draft, stem, target, tools, progress)
        }
        return [target]
    }

    private nonisolated static func writeTable(
        _ file: URL, _ draft: ConversionDraft, _ stem: String, _ target: URL, _ tools: OfficeTools,
        _ progress: @escaping ProgressHandler
    ) async throws -> [URL] {
        let isText = SheetModel.textExtensions.contains(file.pathExtension.lowercased())
        var book = isText ? try SheetModel.readText(file).0
            : ConversionTarget.isOldSheet(file.lastPathComponent) ? try Workbook(old: file) : try Workbook(file)
        switch draft.target {
        case .csv:
            var form = CSVForm()
            form.separator = draft.separator
            let shown = book.sheets.filter { $0.visibility == .visible && $0.kind == .cells }
            let folder = target.deletingLastPathComponent(), ending = form.separator == .tab ? "tsv" : "csv"
            return try shown.enumerated().map { index, sheet in
                // Not everything that names a sheet can name a file.
                let full = shown.count == 1 ? "\(stem).\(ending)" : "\(stem) - \(sheet.name).\(ending)"
                let name = (try? FileName.validated(full)) ?? "\(index + 1).\(ending)"
                let url = folder.appendingPathComponent(name)
                try book.csv(of: sheet.id, form).write(to: url)
                return url
            }
        case .xlsx: try book.write(to: target)
        default:
            book.fitUnknownRows(tools.sheetMeasure.height)
            try await tools.printSheets(await WorkbookEngine(book).state, stem, target, progress)
        }
        return [target]
    }

    // MARK: PDF

    private func convertPDF(
        _ item: FileItem, _ draft: ConversionDraft, _ title: String, _ stem: String, to folder: FilePath
    ) async throws -> [FilePath] {
        // Asks for the password, if there is one.
        let file = try await pdf.addition(try await library.url(for: item.path), for: .copying, pdfQuestions)
        let library = library, target = draft.target, resolution = draft.resolution.rawValue
        return try await jobs.run(title) { progress in
            defer { withExtendedLifetime(file) {} }
            return try await library.create(in: folder) { folder in
                if target.isPicture {
                    let format: PDFPictureFormat = target == .png ? .png : .jpeg
                    return [try await Self.writePictures(of: file, format, resolution, stem, into: folder, progress)]
                }
                var pages: [String] = []
                for page in 0..<file.info.pageCount {
                    try Task.checkCancellation()
                    pages.append(await file.reader.text(of: page))
                    progress(Double(page + 1) / Double(file.info.pageCount))
                }
                let text = pages.joined(separator: "\n\n")
                guard text.contains(where: { !$0.isWhitespace }) else { throw ConversionProblem.noText }
                let url = folder.appendingPathComponent("\(stem).txt")
                try Data(text.utf8).write(to: url)
                return [url]
            }
        }
    }

    /// One page becomes a file, several a folder with a file for each.
    private nonisolated static func writePictures(
        of file: PDFAddition, _ format: PDFPictureFormat, _ resolution: Double, _ stem: String, into folder: URL,
        _ progress: ProgressHandler
    ) async throws -> URL {
        let count = file.info.pageCount, ending = format == .png ? "png" : "jpg"
        let place = count == 1 ? folder : folder.appendingPathComponent(stem, isDirectory: true)
        if count > 1 { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        let digits = String(count).count
        for page in 0..<count {
            try Task.checkCancellation()
            let number = String(page + 1), zeros = String(repeating: "0", count: digits - number.count)
            let name = count == 1 ? stem : "\(stem) \(zeros)\(number)"
            let data = try await file.reader.picture(of: page, as: format, resolution: resolution)
            try data.write(to: place.appendingPathComponent("\(name).\(ending)"))
            progress(Double(page + 1) / Double(count))
        }
        return count == 1 ? folder.appendingPathComponent("\(stem).\(ending)") : place
    }
}
