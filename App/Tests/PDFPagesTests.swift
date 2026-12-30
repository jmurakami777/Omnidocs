import PDFCore
import PDFEngine
import PDFKit
import Testing
import UIKit
@testable import OmniDocs

/// PDFKit decides where a page is on the screen. Everything that is drawn over the page has to agree with that.
@MainActor
struct PDFPagesTests {
    /// Gives an overlay to every page, as the screen does.
    @MainActor
    private final class Provider: NSObject, @preconcurrency PDFPageOverlayViewProvider {
        private let editor: PDFEditor
        private(set) var overlays: [Int: PDFPageOverlay] = [:]

        init(_ editor: PDFEditor) {
            self.editor = editor
        }

        var isComplete: Bool {
            overlays.count == 4 && overlays.values.allSatisfy { $0.window != nil && $0.bounds.width > 0 }
        }

        func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> UIView? {
            guard let number = view.document?.index(for: page) else { return nil }
            let overlay = overlays[number] ?? PDFPageOverlay(page, id: PDFPageID(number))
            overlays[number] = overlay
            overlay.show(editor, needsPencil: false)
            return overlay
        }
    }

    private static let crop = CGRect(x: 40, y: 100, width: 300, height: 420)

    /// Four pages with a hidden margin, each turned by another quarter.
    private func document() throws -> PDFDocument {
        let paper = CGRect(x: 0, y: 0, width: 400, height: 600)
        let data = UIGraphicsPDFRenderer(bounds: paper).pdfData { context in
            for _ in 0..<4 { context.beginPage() }
        }
        let document = try #require(PDFDocument(data: data))
        for index in 0..<4 {
            let page = try #require(document.page(at: index))
            page.setBounds(Self.crop, for: .cropBox)
            page.rotation = index * 90
        }
        return document
    }

    private func editor() -> PDFEditor {
        let pages = (0..<4).map { PDFContents.Page(area: PDFArea(Self.crop), turn: $0 * 90) }
        return PDFEditor(contents: PDFContents(pages: pages), preferences: PDFPreferences()) { _, _, _ in
            PDFSize(width: 10, height: 10)
        }
    }

    /// Otherwise nobody could move the pages with a finger that begins on a field.
    @Test func lockedFieldsLetTheFingerThrough() async throws {
        let paper = CGRect(x: 0, y: 0, width: 400, height: 600)
        let data = UIGraphicsPDFRenderer(bounds: paper).pdfData { $0.beginPage() }
        let document = try #require(PDFDocument(data: data)), page = try #require(document.page(at: 0))
        let area = CGRect(x: 50, y: 200, width: 300, height: 200)
        let field = PDFAnnotation(bounds: area, forType: .widget, withProperties: nil)
        field.widgetFieldType = .text
        field.isMultiline = true
        field.fieldName = "remarks"
        field.isReadOnly = true
        page.addAnnotation(field)
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene), controller = UIViewController()
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        let view = PDFView(frame: window.bounds)
        controller.view = view
        view.autoScales = true
        view.document = document
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(2))

        var touched = view.hitTest(view.convert(CGPoint(x: area.midX, y: area.midY), from: page), with: nil)
        var names: [String] = [], isText = false
        while let next = touched, next !== view {
            names.append("\(type(of: next))")
            if next is UITextView || next is UITextField { isText = true }
            touched = next.superview
        }
        #expect(!names.isEmpty && !isText, "\(names)")
    }

    @Test func overlaysFitTurnedAndCroppedPages() async throws {
        let document = try document(), provider = Provider(editor())
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        // High enough for all pages.
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 2_400)
        let view = PDFView(frame: window.bounds), controller = UIViewController()
        controller.view = view
        view.pageOverlayViewProvider = provider
        view.displayMode = .singlePageContinuous
        view.autoScales = true
        view.isInMarkupMode = true
        view.document = document
        window.rootViewController = controller
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        for _ in 0..<100 where !provider.isComplete { try await Task.sleep(for: .milliseconds(100)) }
        try #require(provider.isComplete, "\(provider.overlays.mapValues(\.frame))")

        for number in 0..<4 {
            let overlay = try #require(provider.overlays[number]), page = try #require(document.page(at: number))
            let placement = try #require(overlay.placement)
            for point in [CGPoint(x: 60, y: 130), CGPoint(x: 320, y: 500), CGPoint(x: 200, y: 200)] {
                let expected = overlay.convert(view.convert(point, from: page), from: view)
                let place = placement.place(of: PDFPoint(point)).cgPoint
                let distance = hypot(place.x - expected.x, place.y - expected.y)
                #expect(distance < 1, "page \(number): \(place) instead of \(expected) in \(overlay.bounds)")
            }
            // Touches arrive only while a tool is in use.
            let middle = view.convert(CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY), from: overlay)
            #expect(view.hitTest(middle, with: nil)?.isDescendant(of: overlay) == true)
        }
        view.isInMarkupMode = false
        let overlay = try #require(provider.overlays[0])
        let middle = view.convert(CGPoint(x: overlay.bounds.midX, y: overlay.bounds.midY), from: overlay)
        #expect(view.hitTest(middle, with: nil)?.isDescendant(of: overlay) != true)
    }
}
