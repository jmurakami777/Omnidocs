import Foundation
import FormulaCore
import PDFKit
import SheetCore
import SlideCore
import StorageCore
import Testing
import UIKit
@testable import OmniDocs

/// Times and memory with files that are larger than usual. The simulator says little about a phone, so the limits only
/// catch what grows out of all proportion. The numbers themselves go to "big-files.txt".
@MainActor
@Suite(.serialized)
struct BigFileTests {
    private static let clock = ContinuousClock()

    private func note(_ line: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["SAMPLE_DIR"] else { return }
        let file = URL(filePath: folder).appending(path: "big-files.txt")
        let old = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        try (old + line + "\n").write(to: file, atomically: true, encoding: .utf8)
    }

    /// What iOS counts when it decides whether an app has to go.
    private var megabytes: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(task_self_trap(), task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    private func milliseconds(_ time: Duration) -> Double { time / .milliseconds(1) }

    @Test func scrollsThroughAHundredThousandCells() async throws {
        let test = try await TestLibrary(), rows = 10_000
        var book = Workbook(sheetName: "Uly")
        for row in 0..<rows {
            for column in 0..<9 {
                let text = column == 0 ? "Setir \(row)" : "\(row * column).25"
                try book.type(text, into: CellPosition(row: row, column: column), of: 1)
            }
            try book.type("=SUM(B\(row + 1):I\(row + 1))", into: CellPosition(row: row, column: 9), of: 1)
        }
        try book.write(to: test.url("Uly.xlsx"))
        let before = megabytes
        let file = DocumentFile(
            path: FilePath(.workspace, ["Uly.xlsx"]), folder: FilePath(), library: test.library, jobs: JobCenter(),
            questions: Prompt(pause: .zero)
        )
        let model = SheetModel(file: file, measure: SheetText.measure)
        let opening = await Self.clock.measure { await model.open() }
        #expect(model.phase == .ready)
        let opened = megabytes

        let grid = SheetGrid(model: model, keyboard: SheetKeyboard(model: model)) { _ in }
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        grid.frame = window.bounds
        window.addSubview(grid)
        window.isHidden = false
        defer { window.isHidden = true }
        grid.show(SheetGrid.Content(
            shown: try #require(model.shown), selection: model.selection, edit: nil, object: nil, zoom: 1, copied: nil
        ))
        grid.layoutIfNeeded()
        var steps: [Double] = []
        for step in 1...300 {
            // As fast as a quick swipe: more than half a screen in each picture.
            let time = Self.clock.measure {
                grid.scroll.contentOffset = CGPoint(x: 0, y: Double(step) * 400)
                grid.layoutIfNeeded()
                CATransaction.flush()
            }
            steps.append(milliseconds(time))
            try await Task.sleep(for: .milliseconds(5))
        }
        let sorted = steps.sorted()
        try note("""
            100,000 cells: opened in \(Int(milliseconds(opening))) ms, \(before) -> \(opened) MB, after scrolling \
            \(megabytes) MB. Main thread for each step: usually \(sorted[150]) ms, slowest \(sorted[299]) ms
            """)
        #expect(grid.geometry.offset.y > 100_000, "The grid did not move")
        #expect(sorted[150] < 16, "Usually \(sorted[150]) ms")
        #expect(opening < .seconds(60))
    }

    @Test func showsTwoHundredSlides() async throws {
        var deck = Deck(Deck.Design.office)
        let first = try #require(deck.slides.first?.id), layout = try #require(deck.usualLayout(after: first))
        for index in 1..<200 {
            let slide = deck.addSlide(layout, at: index)
            deck.add(.shape("roundRect"), frame: SlideFrame(x: 80, y: 190, width: 220, height: 120), to: slide)
        }
        let file = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).pptx")
        try deck.write(to: file)
        let before = megabytes, start = Self.clock.now
        let read = try Deck(file)
        let opened = Self.clock.now
        let target = file.deletingPathExtension().appendingPathExtension("pdf")
        try await SlideRenderer.writePDF(read, title: "200", to: target) { _ in }
        let printed = Self.clock.now
        #expect(PDFDocument(url: target)?.pageCount == 200)
        try note("""
            200 slides: opened in \(Int(milliseconds(start.duration(to: opened)))) ms, as a PDF file in \
            \(Int(milliseconds(opened.duration(to: printed)))) ms, \(before) -> \(megabytes) MB
            """)
        #expect(start.duration(to: printed) < .seconds(60))
    }
}
