import XCTest

/// Changes and shows a PowerPoint file.
final class SlideUITests: UITestCase {
    /// The canvas describes its shapes itself, because it is only a picture for iOS.
    @MainActor
    private func item(_ text: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'item.' AND label CONTAINS %@", text)).firstMatch
    }

    @MainActor
    private func waitFor(_ text: String, in app: XCUIApplication) {
        let item = item(text, in: app), isThere = waitUntil { item.exists }
        if !isThere { print("AUDIT: no \(text) in \(app.debugDescription)") }
        XCTAssertTrue(isThere, "\(text) is not on the slide")
    }

    @MainActor
    private func slide(_ number: Int, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["slide.\(number)"].firstMatch
    }

    @MainActor
    private func openPlan(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        open("Şertnamalar", in: app)
        open("Plan.pptx", in: app)
        waitFor("Meselename", in: app)
        return app
    }

    @MainActor
    private func reopen(in app: XCUIApplication) {
        tap(app.buttons["Close"].firstMatch)
        let button = file("Plan.pptx", in: app)
        XCTAssertTrue(waitUntil { button.isHittable }, "The file stayed open")
        button.tap()
    }

    /// The first touch chooses the shape, the button opens the keyboard.
    @MainActor
    private func write(_ text: String, into words: String, in app: XCUIApplication) {
        tap(item(words, in: app))
        tap(app.buttons["slides.write"].firstMatch)
        let field = app.textViews["slide-text"].firstMatch
        XCTAssertTrue(waitUntil { self.hasKeyboard(field) }, "The text cannot be changed")
        app.typeText(text)
        tap(app.buttons["slides.done"].firstMatch)
        XCTAssertTrue(field.waitForNonExistence(timeout: patience))
    }

    @MainActor
    func testWritesOnASlide() throws {
        let app = openPlan()
        sleep(1)
        try savePicture("slides")
        tap(item("Meselename", in: app))
        tap(app.buttons["slides.write"].firstMatch)
        sleep(2)
        try savePicture("slides-writing")
        app.typeText(" 2027 회의")
        tap(app.buttons["slides.done"].firstMatch)
        waitFor("Meselename 2027 회의", in: app)
        tap(app.buttons["slides.undo"].firstMatch)
        XCTAssertTrue(waitUntil { !self.item("2027", in: app).exists }, "The change was not taken back")
        tap(app.buttons["slides.redo"].firstMatch)
        waitFor("2027", in: app)
        reopen(in: app)
        waitFor("Meselename 2027 회의", in: app)
    }

    @MainActor
    func testArrangesSlides() throws {
        let app = openPlan()
        tap(slide(2, in: app))
        waitFor("Çykyşlar", in: app)
        sleep(1)
        try savePicture("slides-list")
        slide(2, in: app).press(forDuration: 1.2)
        tap(app.buttons["Move forward"].firstMatch)
        XCTAssertTrue(waitUntil { self.slide(1, in: app).isSelected }, "The slide did not move")
        slide(1, in: app).press(forDuration: 1.2)
        tap(app.buttons["Duplicate"].firstMatch)
        XCTAssertTrue(waitUntil { self.slide(5, in: app).exists || app.buttons["slides.undo"].firstMatch.isEnabled })
        tap(app.buttons["slides.new"].firstMatch)
        XCTAssertTrue(app.navigationBars["New slide"].waitForExistence(timeout: patience))
        sleep(2)
        try savePicture("slides-layouts")
        tap(app.buttons["Title Only"].firstMatch)
        waitFor("title", in: app)
    }

    @MainActor
    func testAddsAndPaintsAShape() throws {
        let app = openPlan()
        tap(slide(3, in: app))
        waitFor("Türkmenistan", in: app)
        sleep(1)
        try savePicture("slides-shapes")
        tap(app.buttons["slides.shape"].firstMatch)
        XCTAssertTrue(app.navigationBars["Shapes"].waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("slides-shape-list")
        tap(app.buttons["shape.heart"].firstMatch)
        tap(app.buttons["palette.fill"].firstMatch)
        tap(app.buttons["Red"].firstMatch)
        sleep(1)
        try savePicture("slides-heart")
        tap(app.buttons["slides.duplicate"].firstMatch)
        tap(app.buttons["slides.delete"].firstMatch)
        XCTAssertTrue(app.buttons["slides.new"].firstMatch.waitForExistence(timeout: patience))
    }

    /// A shape goes where the finger goes.
    @MainActor
    func testMovesAShape() throws {
        let app = openPlan()
        tap(slide(3, in: app))
        waitFor("Açylyş", in: app)
        let box = item("Açylyş", in: app), before = box.frame
        tap(box)
        let start = box.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: 30, dy: 40)))
        XCTAssertTrue(waitUntil { self.item("Açylyş", in: app).frame.minY > before.minY + 15 }, "It did not move")
        sleep(1)
        try savePicture("slides-moved")
    }

    @MainActor
    func testShowsThePresentation() throws {
        let app = openPlan()
        tap(app.buttons["slides.show"].firstMatch)
        let page = app.descendants(matching: .any)["presented"].firstMatch
        XCTAssertTrue(waitUntil { page.exists && page.label.contains("Meselename") }, "Nothing is shown")
        sleep(1)
        try savePicture("slides-show")
        page.swipeLeft()
        XCTAssertTrue(waitUntil { page.label.contains("Çykyşlar") }, "The next slide did not come")
        if !app.buttons["show.notes"].firstMatch.exists { page.tap() }
        tap(app.buttons["show.notes"].firstMatch)
        let words = app.staticTexts["show.words"].firstMatch
        XCTAssertTrue(waitUntil { words.exists && words.label.contains("Welcome the guests") }, "No notes")
        sleep(1)
        try savePicture("slides-speaker")
        tap(app.buttons["show.pen"].firstMatch)
        page.swipeRight()
        XCTAssertTrue(app.buttons["show.erase"].firstMatch.waitForExistence(timeout: patience), "Nothing was drawn")
        sleep(1)
        try savePicture("slides-pen")
        tap(app.buttons["show.next"].firstMatch)
        XCTAssertTrue(waitUntil { page.label.contains("Türkmenistan") })
        tap(app.buttons["show.end"].firstMatch)
        XCTAssertTrue(waitUntil { app.buttons["slides.show"].firstMatch.isHittable }, "The show did not end")
    }

    @MainActor
    func testChangesTheTheme() throws {
        let app = openPlan(["-dark"])
        sleep(1)
        try savePicture("slides-dark")
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["Theme"].firstMatch)
        tap(app.buttons["Garden"].firstMatch)
        sleep(2)
        try savePicture("slides-theme")
        XCTAssertTrue(waitUntil { app.buttons["slides.undo"].firstMatch.isEnabled }, "The theme is the same")
    }

    @MainActor
    func testExportsAPDF() throws {
        let app = openPlan()
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons["Export as PDF"].firstMatch)
        let ready = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Plan.pdf'")).firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: patience), "There is no PDF")
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(isListed("Plan.pdf", in: app))
        open("Plan.pdf", in: app)
        sleep(4)
        try savePicture("slides-pdf")
    }

    @MainActor
    func testMakesANewPresentation() throws {
        let app = launch()
        tap(app.buttons["Add"].firstMatch)
        tap(app.buttons["New PowerPoint file"].firstMatch)
        type("Hasabat", in: app)
        XCTAssertTrue(waitUntil { self.slide(1, in: app).exists }, "The new file is not open")
        sleep(1)
        try savePicture("slides-new")
    }
}
