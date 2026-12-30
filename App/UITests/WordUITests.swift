import XCTest

/// Reads and changes a Word file.
final class WordUITests: UITestCase {
    /// The text on the page.
    @MainActor
    private func text(in app: XCUIApplication) -> XCUIElement {
        app.webViews.firstMatch.textViews["Document"].firstMatch
    }

    @MainActor
    private func words(in app: XCUIApplication) -> String { text(in: app).value as? String ?? "" }

    @MainActor
    private func open(_ name: String, showing words: String, in app: XCUIApplication) {
        open(name, in: app)
        XCTAssertTrue(waitUntil { self.text(in: app).exists && self.words(in: app).contains(words) }, "No text")
    }

    @MainActor
    private func openReport(_ arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments)
        open("Şertnamalar", in: app)
        open("Report.docx", showing: "The first point", in: app)
        return app
    }

    @MainActor
    private func reopen(_ name: String, showing words: String, in app: XCUIApplication) {
        tap(app.buttons["Close"].firstMatch)
        let button = file(name, in: app)
        XCTAssertTrue(waitUntil { button.isHittable }, "The file stayed open")
        button.tap()
        XCTAssertTrue(waitUntil { self.words(in: app).contains(words) }, "Not saved: \(self.words(in: app))")
    }

    @MainActor
    private func chooseMore(_ entry: String, in app: XCUIApplication) {
        tap(app.buttons["More"].firstMatch)
        tap(app.buttons[entry].firstMatch)
    }

    /// Puts the cursor into the text. Each letter there is a static text for the test.
    @MainActor
    private func touch(_ words: String, in app: XCUIApplication) {
        let place = app.webViews.firstMatch.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", words))
        tap(place.firstMatch)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience), "No keyboard")
    }

    @MainActor
    func testChangesAText() throws {
        let app = openReport()
        sleep(1)
        try savePicture("word")
        touch("This is an invented report", in: app)
        sleep(1)
        try savePicture("word-keyboard")
        app.typeText("Türkmenistan Привет ")
        XCTAssertTrue(waitUntil { self.words(in: app).contains("Türkmenistan Привет") }, "Nothing was written")
        tap(app.buttons["Bold"].firstMatch)
        app.typeText("strong")
        tap(app.buttons["Marker"].firstMatch)
        tap(app.buttons["Green"].firstMatch)
        app.typeText("marked")
        sleep(1)
        try savePicture("word-colours")
        XCTAssertTrue(waitUntil { self.words(in: app).contains("strongmarked") }, "The keyboard is gone")
        tap(app.buttons["Undo"].firstMatch)
        tap(app.buttons["Hide the keyboard"].firstMatch)
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: patience))
        reopen("Report.docx", showing: "Türkmenistan Привет", in: app)
    }

    @MainActor
    func testInsertsATable() throws {
        let app = openReport()
        touch("The second point", in: app)
        tap(app.buttons["Insert"].firstMatch)
        tap(app.buttons["Table"].firstMatch)
        XCTAssertTrue(app.navigationBars["New table"].waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("word-new-table")
        tap(app.navigationBars["New table"].buttons["Insert"])
        // The cursor is in the first cell.
        let menu = app.buttons["Table"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: patience), "The table is missing")
        sleep(1)
        try savePicture("word-table")
        tap(menu)
        XCTAssertTrue(app.buttons["Row below"].firstMatch.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("word-table-menu")
        tap(app.buttons["Row below"].firstMatch)
        chooseMore("Save", in: app)
    }

    @MainActor
    func testFindsAndReplaces() throws {
        let app = openReport()
        chooseMore("Find and replace", in: app)
        let field = app.textFields["search"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText("meeting")
        let status = app.staticTexts["search-status"].firstMatch
        XCTAssertTrue(waitUntil { status.label == "1 of 30" }, status.label)
        tap(app.buttons["Options"].firstMatch)
        tap(app.buttons["Replace"].firstMatch)
        let replacement = app.textFields["replacement"].firstMatch
        tap(replacement)
        replacement.typeText("visit")
        try savePicture("word-search")
        tap(app.buttons["Replace all"].firstMatch)
        XCTAssertTrue(app.staticTexts["30 places were changed."].waitForExistence(timeout: patience))
        tap(app.buttons["Close the search"].firstMatch)
        reopen("Report.docx", showing: "The date of the visit", in: app)
    }

    @MainActor
    func testShowsComments() throws {
        let app = openReport()
        chooseMore("Comments", in: app)
        XCTAssertTrue(app.staticTexts["Please check this sentence."].firstMatch.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("word-comments")
        tap(app.buttons["Done"].firstMatch)
        touch("The first point", in: app)
        tap(app.buttons["Insert"].firstMatch)
        tap(app.buttons["Comment"].firstMatch)
        let entry = app.descendants(matching: .any)["words"].firstMatch
        XCTAssertTrue(waitUntil { self.hasKeyboard(entry) })
        entry.typeText("Уточнить")
        try savePicture("word-new-comment")
        tap(app.navigationBars["New comment"].buttons["Save"])
        sleep(1)
        chooseMore("Comments", in: app)
        XCTAssertTrue(app.staticTexts["Уточнить"].firstMatch.waitForExistence(timeout: patience))
    }

    @MainActor
    func testShowsThePaperInDarkMode() throws {
        let app = openReport(["-dark", "-wordPaper", "YES"])
        sleep(2)
        try savePicture("word-paper")
        chooseMore("Contents", in: app)
        XCTAssertTrue(app.navigationBars["Contents"].waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("word-contents")
        tap(app.buttons["제3장. 예시"].firstMatch)
        sleep(1)
        chooseMore("Count the words", in: app)
        XCTAssertTrue(app.staticTexts["Whole text"].firstMatch.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("word-count")
    }

    @MainActor
    func testMakesANewFile() throws {
        let app = launch()
        tap(app.buttons["Add"].firstMatch)
        tap(app.buttons["New Word document"].firstMatch)
        type("Şertnama", in: app)
        XCTAssertTrue(text(in: app).waitForExistence(timeout: patience))
        text(in: app).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: patience), "No keyboard")
        app.typeText("Preamble")
        try savePicture("word-new-file")
        reopen("Şertnama.docx", showing: "Preamble", in: app)
    }

    /// Korean letters are put together out of several keys, which is hard for every editor in a web page.
    @MainActor
    func testTypesKorean() throws {
        let app = openReport([
            "-AppleKeyboards", "(\"en_US@sw=QWERTY;hw=Automatic\", \"ko_KR@sw=Korean;hw=Automatic\")",
        ])
        touch("The first point", in: app)
        let next = app.buttons["Next keyboard"].firstMatch
        if next.waitForExistence(timeout: 10) { next.tap() }
        sleep(1)
        try savePicture("word-korean-keyboard")
        for key in ["ㅎ", "ㅏ", "ㄴ", "ㄱ", "ㅜ", "ㄱ"] { tap(app.keys[key].firstMatch) }
        XCTAssertTrue(waitUntil { self.words(in: app).contains("한국") }, self.words(in: app))
        try savePicture("word-korean")
        app.keys["delete"].firstMatch.tap()
        XCTAssertTrue(waitUntil { self.words(in: app).contains("한구") && !self.words(in: app).contains("한국") })
        reopen("Report.docx", showing: "한구", in: app)
    }
}
