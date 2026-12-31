import XCTest

/// Makes, fills in and exports forms.
final class FormUITests: UITestCase {
    @MainActor
    private func openVisitors() -> XCUIApplication {
        let app = launch()
        open("회의 자료", thenOpen: "Visitors.omniform", in: app)
        XCTAssertTrue(app.staticTexts["Your name, required"].firstMatch.waitForExistence(timeout: patience))
        return app
    }

    @MainActor
    private func write(_ text: String, into identifier: String, in app: XCUIApplication) {
        let field = app.descendants(matching: .any)[identifier].firstMatch
        tap(field)
        XCTAssertTrue(waitUntil { self.hasKeyboard(field) }, "\(identifier) got no cursor")
        field.typeText(text)
    }

    @MainActor
    private func go(to page: String, in app: XCUIApplication) { tap(app.segmentedControls.buttons[page].firstMatch) }

    @MainActor
    private func scroll(to element: XCUIElement, in app: XCUIApplication) {
        // Above the keyboard, which can cover the lower half.
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        for _ in 0..<12 where !element.isHittable { start.press(forDuration: 0.05, thenDragTo: end) }
    }

    @MainActor
    func testMakesAForm() throws {
        let app = launch()
        tap(app.buttons["Add"].firstMatch)
        tap(app.buttons["New form"].firstMatch)
        type("Sorag", in: app)
        tap(app.buttons["add question"].firstMatch)
        sleep(1)
        try savePicture("form-kinds")
        tap("Choice", in: app)
        write("Lunch", into: "question title", in: app)
        write("Fish", into: "option 1", in: app)
        write("Rice", into: "option 2", in: app)
        try savePicture("form-question")
        tap(app.navigationBars.buttons.firstMatch)
        XCTAssertTrue(app.staticTexts["Lunch"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("form-questions")
        go(to: "Fill in", in: app)
        tap(app.buttons["Rice"].firstMatch)
        tap(app.buttons["send"].firstMatch)
        XCTAssertTrue(app.staticTexts["Thank you"].firstMatch.waitForExistence(timeout: patience))
        go(to: "Answers", in: app)
        XCTAssertTrue(app.staticTexts["Rice"].firstMatch.waitForExistence(timeout: patience))
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(waitUntil { self.file("Sorag.omniform", in: app).isHittable }, "The form stayed open")
    }

    @MainActor
    func testFillsInAForm() throws {
        let app = openVisitors()
        try savePicture("form-fill")
        let send = app.buttons["send"].firstMatch
        scroll(to: send, in: app)
        send.tap()
        // It goes back to the question that needs an answer.
        XCTAssertTrue(waitUntil { app.staticTexts["Your name, required"].firstMatch.isHittable })
        try savePicture("form-missing")
        write("B. Guest", into: "answer 1", in: app)
        let sign = app.buttons["Sign here"].firstMatch
        scroll(to: sign, in: app)
        sign.tap()
        let pad = app.descendants(matching: .any)["signature pad"].firstMatch
        XCTAssertTrue(pad.waitForExistence(timeout: patience))
        sleep(1)
        let start = pad.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3))
        start.press(forDuration: 0.1, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.6)))
        tap(app.buttons["Use this signature"].firstMatch)
        XCTAssertTrue(app.buttons["Sign again"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("form-signed")
        scroll(to: send, in: app)
        tap(send)
        XCTAssertTrue(app.staticTexts["Thank you"].firstMatch.waitForExistence(timeout: patience))
        go(to: "Answers", in: app)
        try savePicture("form-answers")
        tap(app.staticTexts["B. Guest"].firstMatch)
        XCTAssertTrue(app.staticTexts["Signature.png"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("form-answer")
    }

    @MainActor
    func testExportsAnswers() throws {
        let app = openVisitors()
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["Excel"].firstMatch)
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Visitors - answers.xlsx"))
        XCTAssertTrue(message.firstMatch.waitForExistence(timeout: patience))
        try savePicture("form-exported")
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(file("Visitors - answers.xlsx", in: app).waitForExistence(timeout: patience))
    }

    /// Only the page before the internet. Nothing is sent to Microsoft.
    @MainActor
    func testOffersMicrosoftForms() throws {
        let app = launch()
        openSidebar(app)
        tap(app.descendants(matching: .any)["sidebar.microsoftForms"].firstMatch)
        XCTAssertTrue(app.buttons["Open Microsoft Forms"].firstMatch.waitForExistence(timeout: patience))
        let fill = app.buttons["Fill in this form"].firstMatch
        XCTAssertFalse(fill.isEnabled)
        write("forms.office.com/r/abc", into: "form link", in: app)
        XCTAssertTrue(waitUntil { fill.isEnabled })
        try savePicture("form-microsoft")
    }
}
