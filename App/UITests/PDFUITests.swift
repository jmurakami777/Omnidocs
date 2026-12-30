import XCTest

/// Reads an invented document with twelve pages.
final class PDFUITests: UITestCase {
    @MainActor
    func testReadsAPDF() throws {
        let app = open("Handbook.pdf")
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 1 of 12" }, page(in: app))
        sleep(2) // iOS draws the pages in its own time.
        try savePicture("pdf")

        app.buttons["Search"].firstMatch.tap()
        let field = app.textFields["search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText("sertnama")
        XCTAssertTrue(waitUntil { self.status(in: app) == "1 of 3" }, status(in: app))
        app.buttons["Next place"].firstMatch.tap()
        XCTAssertTrue(waitUntil { self.status(in: app) == "2 of 3" }, status(in: app))
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 5 of 12" }, page(in: app))
        try savePicture("pdf-search")
        app.buttons["All places"].firstMatch.tap()
        let last = button(with: "Page 9", in: app)
        XCTAssertTrue(last.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-results")
        last.tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 9 of 12" }, page(in: app))
        app.buttons["Close the search"].firstMatch.tap()

        openPanel(in: app)
        XCTAssertTrue(app.buttons["Page 7"].firstMatch.waitForExistence(timeout: patience))
        sleep(2)
        try savePicture("pdf-pages")
        app.buttons["Contents"].firstMatch.tap()
        let chapter = button(with: "Глава 2", in: app)
        XCTAssertTrue(chapter.waitForExistence(timeout: patience))
        try savePicture("pdf-contents")
        chapter.tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 5 of 12" }, page(in: app))
    }

    @MainActor
    func testRemembersThePageAndBookmarks() throws {
        let app = open("Handbook.pdf")
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 1 of 12" }, page(in: app))
        app.buttons["page"].firstMatch.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText("8")
        app.alerts.buttons["Go"].tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 8 of 12" }, page(in: app))
        app.buttons["Add a bookmark"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Remove the bookmark"].firstMatch.waitForExistence(timeout: patience))

        chooseView("Always dark", in: app)
        sleep(2)
        try savePicture("pdf-dark")
        chooseView("Original colours", in: app)
        chooseView("Page by page", in: app)
        sleep(2)
        XCTAssertEqual(page(in: app), "Page 8 of 12")
        try savePicture("pdf-one-page")
        chooseView("Continuous", in: app)

        app.buttons["Close"].firstMatch.tap()
        let handbook = file("Handbook.pdf", in: app)
        XCTAssertTrue(waitUntil { handbook.isHittable }, "The file stayed open")
        handbook.tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 8 of 12" }, page(in: app))
    }

    @MainActor
    func testMarksUpAPDF() throws {
        let app = open("Handbook.pdf")
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 1 of 12" }, page(in: app))
        tap(app.buttons["Mark up"].firstMatch)
        let undo = app.buttons["Undo"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: patience))
        XCTAssertFalse(undo.isEnabled)
        // The second line of the page.
        drag(from: (62, 206), to: (250, 206), in: app)
        XCTAssertTrue(waitUntil { undo.isEnabled }, "No words were marked")
        try savePicture("pdf-words")

        choose("Rectangle", in: app)
        drag(from: (400, 50), to: (480, 100), in: app)
        choose("Arrow", in: app)
        drag(from: (500, 100), to: (570, 60), in: app)
        choose("Pen", in: app)
        drag(from: (400, 130), to: (560, 150), in: app)
        choose("Text", in: app)
        place(470, 190, in: app).tap()
        let words = app.textViews["words"].firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: patience))
        words.typeText("Öwezow, Иванова")
        tap(app.navigationBars["Text"].buttons["Save"])
        XCTAssertTrue(words.waitForNonExistence(timeout: patience))

        choose("Select", in: app)
        place(440, 75, in: app).tap()
        let duplicate = app.buttons["Duplicate"].firstMatch
        XCTAssertTrue(duplicate.waitForExistence(timeout: patience), "The rectangle cannot be selected")
        // The dot at its lower left corner.
        drag(from: (400, 100), to: (380, 115), in: app)
        sleep(1)
        try savePicture("pdf-marks")
        tap(app.buttons["Done"].firstMatch)
        tap(app.buttons["Close"].firstMatch)

        let handbook = file("Handbook.pdf", in: app)
        XCTAssertTrue(waitUntil { handbook.isHittable }, "The file stayed open")
        handbook.tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 1 of 12" }, page(in: app))
        tap(app.buttons["Mark up"].firstMatch)
        choose("Select", in: app)
        // The rectangle reaches this place only since its corner was dragged.
        place(385, 110, in: app).tap()
        XCTAssertTrue(duplicate.waitForExistence(timeout: patience), "The marks were not saved")
        try savePicture("pdf-saved")
    }

    /// A place on the first page, in points from its upper left corner.
    @MainActor
    private func place(_ x: Double, _ y: Double, in app: XCUIApplication) -> XCUICoordinate {
        let paper = app.descendants(matching: .any)["paper 1"].firstMatch
        if !paper.waitForExistence(timeout: 10) { print("AUDIT: no paper in \(app.debugDescription)") }
        return paper.coordinate(withNormalizedOffset: CGVector(dx: x / 595, dy: y / 842))
    }

    @MainActor
    private func drag(from start: (Double, Double), to end: (Double, Double), in app: XCUIApplication) {
        place(start.0, start.1, in: app).press(forDuration: 0.05, thenDragTo: place(end.0, end.1, in: app))
    }

    /// The tools that do not fit on the screen come into view by themselves.
    @MainActor
    private func choose(_ tool: String, in app: XCUIApplication) {
        let button = app.buttons[tool].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience))
        button.tap()
        XCTAssertTrue(waitUntil { button.isSelected }, "\(tool) was not chosen")
    }

    @MainActor
    private func chooseView(_ entry: String, in app: XCUIApplication) {
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["View"].firstMatch)
        tap(app.buttons[entry].firstMatch)
    }

    @MainActor
    private func open(_ name: String) -> XCUIApplication {
        let app = launch()
        open("Şertnamalar", in: app)
        open(name, in: app)
        return app
    }

    @MainActor
    private func button(with text: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Which of the places that were found is shown.
    @MainActor
    private func status(in app: XCUIApplication) -> String {
        let text = app.staticTexts["search-status"].firstMatch
        return text.exists ? text.label : "No status"
    }

    @MainActor
    private func page(in app: XCUIApplication) -> String {
        let button = app.buttons["page"].firstMatch
        return button.exists ? button.label : "No page"
    }

    @MainActor
    private func openPanel(in app: XCUIApplication) {
        if app.buttons["Contents"].firstMatch.exists { return }
        app.buttons["Pages and contents"].firstMatch.tap()
    }
}
