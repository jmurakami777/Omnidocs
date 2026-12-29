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

        app.buttons["View"].firstMatch.tap()
        app.buttons["Always dark"].firstMatch.tap()
        sleep(2)
        try savePicture("pdf-dark")
        app.buttons["View"].firstMatch.tap()
        app.buttons["Original colours"].firstMatch.tap()
        app.buttons["View"].firstMatch.tap()
        app.buttons["Page by page"].firstMatch.tap()
        sleep(2)
        XCTAssertEqual(page(in: app), "Page 8 of 12")
        try savePicture("pdf-one-page")
        app.buttons["View"].firstMatch.tap()
        app.buttons["Continuous"].firstMatch.tap()

        app.buttons["Close"].firstMatch.tap()
        let handbook = file("Handbook.pdf", in: app)
        XCTAssertTrue(waitUntil { handbook.isHittable }, "The file stayed open")
        handbook.tap()
        XCTAssertTrue(waitUntil { self.page(in: app) == "Page 8 of 12" }, page(in: app))
    }

    @MainActor
    private func open(_ name: String) -> XCUIApplication {
        let app = launch()
        file("Şertnamalar", in: app).tap()
        file(name, in: app).tap()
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
