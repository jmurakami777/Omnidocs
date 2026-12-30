import FormulaCore
import SheetCore
import SwiftUI
import UIKit

enum SheetPrintProblem: LocalizedError {
    case nothing

    var errorDescription: String? { "There is nothing to print in this file." }
}

/// The sheets of a workbook as the pages of a PDF file, as their author has set them up.
enum SheetPrinter {
    private struct Job {
        let shown: ShownSheet
        let setup: SheetPrintSetup
        let plan: SheetPrintPlan
        /// By the number of the object.
        let pictures: [Int: UIImage]
    }

    nonisolated static func writePDF(
        _ state: WorkbookEngine.State, title: String, to target: URL, _ progress: ProgressHandler
    ) async throws {
        var jobs: [Job] = []
        for sheet in state.book.sheets where sheet.visibility == .visible && sheet.kind == .cells {
            try Task.checkCancellation()
            if let job = try await job(ShownSheet(state, id: sheet.id)) { jobs.append(job) }
        }
        let count = jobs.reduce(0) { $0 + $1.plan.pages.count }
        guard count > 0 else { throw SheetPrintProblem.nothing }
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "OmniDocs"]
        let first = CGRect(origin: .zero, size: jobs[0].plan.paper)
        var done = 0
        try UIGraphicsPDFRenderer(bounds: first, format: format).writePDF(to: target) { context in
            for job in jobs {
                for page in job.plan.pages {
                    // The file is thrown away when the work was stopped.
                    if Task.isCancelled { return }
                    context.beginPage(withBounds: CGRect(origin: .zero, size: job.plan.paper), pageInfo: [:])
                    autoreleasepool { draw(page, of: job, in: context.cgContext) }
                    done += 1
                    progress(Double(done) / Double(count))
                }
            }
        }
        try Task.checkCancellation()
    }

    nonisolated private static func job(_ shown: ShownSheet) async throws -> Job? {
        let setup = shown.book.printSetup(of: shown.sheet.id)
        var used = try shown.book.printedCells(of: shown.sheet.id).map {
            try SheetCellPlan.withLongTexts($0, of: shown, width: SheetText.measure.width)
        }
        for object in shown.objects {
            let box = object.place.box(columns: shown.columns, rows: shown.rows)
            let last = CellPosition(
                row: shown.rows.index(at: box.y + box.height), column: shown.columns.index(at: box.x + box.width)
            )
            let end = used?.end ?? last
            used = CellRange(
                CellPosition(row: 0, column: 0),
                CellPosition(row: max(end.row, last.row), column: max(end.column, last.column))
            )
        }
        let plan = try SheetPrintPlan(setup, used: used, columns: shown.columns, rows: shown.rows)
        guard !plan.pages.isEmpty else { return nil }
        var pictures: [Int: UIImage] = [:]
        for object in shown.objects {
            pictures[object.id] = await picture(of: object, in: shown)
        }
        return Job(shown: shown, setup: setup, plan: plan, pictures: pictures)
    }

    // MARK: Pages

    nonisolated private static func draw(_ page: SheetPrintPlan.Page, of job: Job, in context: CGContext) {
        let shown = job.shown, scale = page.scale, margins = job.setup.margins
        func box(_ rows: ClosedRange<Int>, _ columns: ClosedRange<Int>) -> CGRect {
            let x = shown.columns.start(of: columns.lowerBound), y = shown.rows.start(of: rows.lowerBound)
            return CGRect(
                x: x * scale, y: y * scale, width: (shown.columns.end(of: columns.upperBound) - x) * scale,
                height: (shown.rows.end(of: rows.upperBound) - y) * scale
            )
        }
        let body = box(page.cells.rows, page.cells.columns)
        let above = page.titleRows.map { box($0, page.cells.columns) }
        let beside = page.titleColumns.map { box(page.cells.rows, $0) }
        let width = body.width + (beside?.width ?? 0), room = job.plan.paper.width - margins.left - margins.right
        let left = margins.left + (job.setup.isCentered ? max((room - width) / 2, 0) : 0), top = margins.top
        let inner = CGPoint(x: left + (beside?.width ?? 0), y: top + (above?.height ?? 0))
        draw(body, at: inner, of: job, scale, in: context)
        if let above { draw(above, at: CGPoint(x: inner.x, y: top), of: job, scale, in: context) }
        if let beside { draw(beside, at: CGPoint(x: left, y: inner.y), of: job, scale, in: context) }
        if let rows = page.titleRows, let columns = page.titleColumns {
            draw(box(rows, columns), at: CGPoint(x: left, y: top), of: job, scale, in: context)
        }
    }

    /// - Parameter area: of the sheet, with the scale.
    nonisolated private static func draw(
        _ area: CGRect, at place: CGPoint, of job: Job, _ scale: Double, in context: CGContext
    ) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: place.x, y: place.y)
        // The lines at the edges stand half outside.
        context.clip(to: CGRect(origin: .zero, size: area.size).insetBy(dx: -1, dy: -1))
        SheetPainter(
            onPaper: job.shown, scale: scale, area: area, showsGrid: job.setup.showsGridLines, in: context
        ).draw()
        for object in job.shown.objects {
            let box = object.place.box(columns: job.shown.columns, rows: job.shown.rows)
            let frame = CGRect(
                x: box.x * scale - area.minX, y: box.y * scale - area.minY, width: box.width * scale,
                height: box.height * scale
            )
            guard frame.intersects(CGRect(origin: .zero, size: area.size)) else { continue }
            if let picture = job.pictures[object.id] {
                picture.draw(in: frame)
            } else {
                drawPlaceholder(for: object, frame, scale)
            }
        }
    }

    nonisolated private static func drawPlaceholder(for object: SheetObject, _ frame: CGRect, _ scale: Double) {
        UIColor(rgb: 0xF2F3EE).setFill()
        UIRectFill(frame)
        let title = switch object.content {
        case .chart: "Chart"
        case .picture: "Picture"
        case .other(let title): title
        }
        let text = NSAttributedString(string: title, attributes: [
            .font: UIFont.systemFont(ofSize: 12 * scale), .foregroundColor: UIColor(rgb: 0x5B635E),
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
    }

    // MARK: Charts and pictures

    nonisolated private static func picture(of object: SheetObject, in shown: ShownSheet) async -> UIImage? {
        switch object.content {
        case .picture(let name):
            guard let data = try? shown.book.media(name), let picture = try? PictureFile(data) else { return nil }
            return UIImage(data: picture.data)
        case .chart(let chart):
            guard let data = shown.charts[object.id] else { return nil }
            let box = object.place.box(columns: shown.columns, rows: shown.rows)
            return await image(of: chart, data, CGSize(width: box.width, height: box.height))
        case .other: return nil
        }
    }

    /// Charts of SwiftUI can only be drawn on the main actor. Three points for each point are enough for paper.
    @MainActor
    private static func image(of chart: SheetChart, _ data: SheetChartData, _ size: CGSize) -> UIImage? {
        guard size.width > 1, size.height > 1 else { return nil }
        let view = SheetChartView(chart: chart, data: data, zoom: 1).frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        renderer.isOpaque = true
        return renderer.uiImage
    }
}
