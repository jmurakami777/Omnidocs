import XCTest

/// What the tests of all PDF screens have in common.
class PDFUITestCase: UITestCase {
    /// A place on the first page, in points from its upper left corner. PDFKit describes the pages by itself, as parts
    /// of one long text, and leaves out the views that lie over them.
    @MainActor
    func place(_ x: Double, _ y: Double, in app: XCUIApplication) -> XCUICoordinate {
        let paper = app.descendants(matching: .any)["pages"].firstMatch.textViews.firstMatch.otherElements.firstMatch
        if !paper.waitForExistence(timeout: 10) { print("AUDIT: no paper in \(app.debugDescription)") }
        // On an iPad only the upper part of a page is on the screen. The lower bar covers 100 points.
        for _ in 0..<4 {
            let height = paper.frame.minY + paper.frame.height * y / 842
            let isTooLow = height > app.frame.height - 100
            guard isTooLow || height < 90 else { break }
            // Beside the text and the fields.
            let low = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.7))
            let high = app.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.4))
            (isTooLow ? low : high).press(forDuration: 0.05, thenDragTo: isTooLow ? high : low)
            sleep(1)
        }
        return paper.coordinate(withNormalizedOffset: CGVector(dx: x / 595, dy: y / 842))
    }

    @MainActor
    func drag(from start: (Double, Double), to end: (Double, Double), in app: XCUIApplication) {
        place(start.0, start.1, in: app).press(forDuration: 0.05, thenDragTo: place(end.0, end.1, in: app))
    }

    /// Opens a file and waits for its first page.
    @MainActor
    func open(_ name: String, pages: Int) -> XCUIApplication {
        let app = launch()
        open("Şertnamalar", in: app)
        open(name, in: app)
        waitForPage(1, of: pages, in: app)
        return app
    }

    /// Goes back to the files, and into the same file again.
    @MainActor
    func reopen(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["Close"].firstMatch)
        let button = file(name, in: app)
        XCTAssertTrue(waitUntil { button.isHittable }, "The file stayed open")
        button.tap()
    }

    @MainActor
    func waitForPage(_ page: Int, of count: Int, in app: XCUIApplication) {
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page \(page) of \(count)" }, self.page(in: app))
    }

    @MainActor
    func chooseMore(_ entry: String, in app: XCUIApplication) {
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons[entry].firstMatch)
    }

    @MainActor
    func search(_ words: String, in app: XCUIApplication) {
        tap(app.buttons["Search"].firstMatch)
        let field = app.textFields["search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText(words)
    }

    @MainActor
    func waitForStatus(_ status: String, in app: XCUIApplication) {
        XCTAssertTrue(waitUntil { self.status(in: app) == status }, self.status(in: app))
    }

    @MainActor
    func button(with text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Which of the places that were found is shown.
    @MainActor
    func status(in app: XCUIApplication) -> String {
        let text = app.staticTexts["search-status"].firstMatch
        return text.exists ? text.label : "No status"
    }

    @MainActor
    func page(in app: XCUIApplication) -> String {
        let button = app.buttons["page"].firstMatch
        return button.exists ? button.label : "No page"
    }
}
