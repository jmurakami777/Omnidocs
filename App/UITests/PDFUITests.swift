import XCTest

/// Reads an invented document with twelve pages, and draws on it.
final class PDFUITests: PDFUITestCase {
    @MainActor
    func testReadsAPDF() throws {
        let app = open("Handbook.pdf", pages: 12)
        sleep(2) // iOS draws the pages in its own time.
        try savePicture("pdf")

        search("sertnama", in: app)
        waitForStatus("1 of 3", in: app)
        app.buttons["Next place"].firstMatch.tap()
        waitForStatus("2 of 3", in: app)
        waitForPage(5, of: 12, in: app)
        try savePicture("pdf-search")
        app.buttons["All places"].firstMatch.tap()
        let last = button(with: "Page 9", in: app)
        XCTAssertTrue(last.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-results")
        last.tap()
        waitForPage(9, of: 12, in: app)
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
        waitForPage(5, of: 12, in: app)
    }

    @MainActor
    func testRemembersThePageAndBookmarks() throws {
        let app = open("Handbook.pdf", pages: 12)
        app.buttons["page"].firstMatch.tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText("8")
        app.alerts.buttons["Go"].tap()
        waitForPage(8, of: 12, in: app)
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

        reopen("Handbook.pdf", in: app)
        waitForPage(8, of: 12, in: app)
    }

    @MainActor
    func testMarksUpAPDF() throws {
        let app = open("Handbook.pdf", pages: 12)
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
        reopen("Handbook.pdf", in: app)
        waitForPage(1, of: 12, in: app)
        tap(app.buttons["Mark up"].firstMatch)
        choose("Select", in: app)
        // The rectangle reaches this place only since its corner was dragged.
        place(385, 110, in: app).tap()
        XCTAssertTrue(duplicate.waitForExistence(timeout: patience), "The marks were not saved")
        try savePicture("pdf-saved")
    }

    /// The tools that do not fit on the screen come into view by themselves.
    @MainActor
    private func choose(_ tool: String, in app: XCUIApplication) {
        let button = app.buttons[tool].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience))
        for _ in 0..<4 {
            let isTooFar = button.frame.maxX > app.frame.width - 8
            guard isTooFar || button.frame.minX < 8 else { break }
            let row = app.coordinate(withNormalizedOffset: .zero), height = button.frame.midY
            let left = row.withOffset(CGVector(dx: 90, dy: height))
            let right = row.withOffset(CGVector(dx: 330, dy: height))
            (isTooFar ? right : left).press(forDuration: 0.05, thenDragTo: isTooFar ? left : right)
        }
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
    private func openPanel(in app: XCUIApplication) {
        if app.buttons["Contents"].firstMatch.exists { return }
        app.buttons["Pages and contents"].firstMatch.tap()
    }
}
