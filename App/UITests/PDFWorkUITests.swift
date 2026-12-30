import XCTest

/// Fills in a form, and does what changes a whole file.
final class PDFWorkUITests: PDFUITestCase {
    @MainActor
    func testFillsInAForm() throws {
        let app = open("Application.pdf", pages: 1)
        sleep(2)
        try savePicture("pdf-form-empty")
        // Buttons change at once.
        place(68, 392, in: app).tap()
        place(308, 252, in: app).tap()
        // The line for the name opens the list of all fields, ready for typing.
        place(300, 132, in: app).tap()
        let name = app.textFields["field name"].firstMatch
        let isReady = waitUntil { self.hasKeyboard(name) }
        if !isReady { try savePicture("pdf-form-problem") }
        XCTAssertTrue(isReady, "The field does not take the keyboard")
        name.typeText("Öwezow Иванова")
        let born = app.textFields["field born"].firstMatch
        born.tap()
        born.typeText("01.02.1990")
        XCTAssertTrue(waitUntil { born.value as? String == "01.02.1990" }, "Letters are missing: \(born.value ?? "")")
        try savePicture("pdf-form-fields")
        button(with: "Country", in: app).tap()
        tap(app.buttons["Korea"].firstMatch)
        tap(app.buttons["Done"].firstMatch)

        sleep(2) // The keyboard and the panel leave.
        place(300, 457, in: app).tap()
        let pad = app.descendants(matching: .any)["signature pad"].firstMatch
        if !pad.waitForExistence(timeout: patience) { try savePicture("pdf-signature-problem") }
        XCTAssertTrue(pad.exists, "The field for the signature does not open")
        sleep(1)
        for (start, end) in [((0.2, 0.3), (0.4, 0.7)), ((0.4, 0.7), (0.6, 0.3)), ((0.55, 0.5), (0.8, 0.45))] {
            pad.coordinate(withNormalizedOffset: CGVector(dx: start.0, dy: start.1)).press(
                forDuration: 0.05, thenDragTo: pad.coordinate(withNormalizedOffset: CGVector(dx: end.0, dy: end.1))
            )
        }
        try savePicture("pdf-form-signature")
        tap(app.buttons["Use this signature"].firstMatch)
        XCTAssertTrue(pad.waitForNonExistence(timeout: patience))
        sleep(2)
        try savePicture("pdf-form")

        // The signature can still be moved. That ends first.
        tap(app.buttons["Done"].firstMatch)
        reopen("Application.pdf", in: app)
        waitForPage(1, of: 1, in: app)
        place(300, 132, in: app).tap()
        XCTAssertTrue(waitUntil { name.exists && name.value as? String == "Öwezow Иванова" }, "Nothing was saved")
        XCTAssertEqual(born.value as? String, "01.02.1990")
    }

    @MainActor
    func testArrangesPages() throws {
        let app = open("Handbook.pdf", pages: 12)
        tap(app.buttons["More"].firstMatch)
        XCTAssertTrue(app.buttons["Arrange the pages"].firstMatch.waitForExistence(timeout: patience))
        sleep(1) // The menu is still opening.
        try savePicture("pdf-menu")
        tap(app.buttons["Arrange the pages"].firstMatch)
        tap(app.buttons["Page 2"].firstMatch)
        tap(app.buttons["Page 3"].firstMatch)
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: patience))
        tap(app.buttons["Turn"].firstMatch)
        sleep(2)
        try savePicture("pdf-organizer")
        tap(app.buttons["Delete"].firstMatch)
        XCTAssertTrue(app.buttons["Page 2, was 4"].firstMatch.waitForExistence(timeout: patience))

        app.buttons["Page 1"].firstMatch.press(forDuration: 1.2)
        tap(app.buttons["Crop"].firstMatch)
        let corner = app.descendants(matching: .any)["Upper left corner"].firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: patience))
        sleep(2)
        let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 30, dy: 60)))
        try savePicture("pdf-crop")
        tap(app.navigationBars["Crop"].buttons["Crop"])
        tap(app.buttons["Add"].firstMatch)
        tap(app.buttons["Blank page"].firstMatch)
        XCTAssertTrue(app.buttons["Page 11, blank"].firstMatch.waitForExistence(timeout: patience))
        tap(app.buttons["Done"].firstMatch)
        waitForPage(1, of: 11, in: app)
        sleep(2)
        try savePicture("pdf-arranged")
    }

    @MainActor
    func testMovesAndSplitsPages() throws {
        let app = open("Handbook.pdf", pages: 12)
        chooseMore("Arrange the pages", in: app)
        let third = app.buttons["Page 3"].firstMatch, first = app.buttons["Page 1"].firstMatch
        XCTAssertTrue(third.waitForExistence(timeout: patience))
        sleep(2)
        // A slow simulator sometimes misses the beginning of a drag.
        let moved = app.buttons["Page 1, was 3"].firstMatch
        for _ in 0..<3 where !moved.exists && third.exists {
            third.press(forDuration: 1.5, thenDragTo: first, withVelocity: .slow, thenHoldForDuration: 1)
            _ = moved.waitForExistence(timeout: 15)
        }
        XCTAssertTrue(moved.exists, "The page did not move")

        tap(app.buttons["New PDF"].firstMatch)
        tap(app.buttons["Split into several files"].firstMatch)
        let numbers = app.textFields["page numbers"].firstMatch
        tap(numbers)
        numbers.typeText("1-4, 5-8, 9-")
        try savePicture("pdf-split")
        tap(app.navigationBars["Split"].buttons["Split"])
        let message = app.staticTexts["3 new files are ready."].firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: patience))
        try savePicture("pdf-split-done")
        tap(app.buttons["Cancel"].firstMatch)
        tap(app.buttons["Give up"].firstMatch)
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(isListed("Handbook, pages 1-4.pdf", in: app))
    }

    @MainActor
    func testBlacksOut() throws {
        let app = open("Handbook.pdf", pages: 12)
        chooseMore("Black out", in: app)
        // The second line of the page.
        drag(from: (62, 206), to: (250, 206), in: app)
        XCTAssertTrue(app.staticTexts["1 area is marked"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("pdf-black-out-marked")
        tap(app.buttons["Black out"].firstMatch)
        let start = app.buttons["Black out in this file"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-black-out-question")
        tap(start)
        // The same line stands on other pages, too.
        XCTAssertTrue(button(with: "on pages", in: app).waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-black-out-places")
        tap(app.navigationBars["Check these places"].buttons["Done"])
        sleep(2)
        try savePicture("pdf-black-out")
        // Five times on each of the twelve pages, but for one.
        search("подъезд", in: app)
        waitForStatus("1 of 59", in: app)
    }

    @MainActor
    func testProtectsAFile() throws {
        let app = open("Application.pdf", pages: 1)
        chooseMore("Protect", in: app)
        for title in ["Password", "Repeat the password"] {
            let field = app.secureTextFields[title].firstMatch
            tap(field)
            field.typeText("secret")
        }
        let protect = app.navigationBars["Protect"].buttons["Protect"]
        XCTAssertTrue(waitUntil { protect.isEnabled }, "The passwords are not accepted")
        try savePicture("pdf-protect")
        tap(protect)
        XCTAssertTrue(app.navigationBars["Protect"].waitForNonExistence(timeout: patience))
        sleep(3) // The new version is written after the sheet has left.

        reopen("Application.pdf", in: app)
        let password = app.secureTextFields["Password"].firstMatch
        tap(password)
        try savePicture("pdf-locked")
        password.typeText("secret\n")
        waitForPage(1, of: 1, in: app)
    }

    @MainActor
    func testRecognizesText() throws {
        let app = open("Scan.pdf", pages: 1)
        chooseMore("Recognize text", in: app)
        let start = app.navigationBars["Recognize text"].buttons["Start"]
        XCTAssertTrue(start.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-recognize")
        tap(start)
        let message = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'can be searched now'")).firstMatch
        XCTAssertTrue(message.waitForExistence(timeout: patience))
        search("protocol", in: app)
        waitForStatus("1 of 1", in: app)
        sleep(1)
        try savePicture("pdf-recognized")
    }

    @MainActor
    func testMergesFiles() throws {
        let app = launch()
        app.buttons["View"].firstMatch.tap()
        app.buttons["Select"].firstMatch.tap()
        open("Annex 2.pdf", in: app)
        open("Annex 10.pdf", in: app)
        tap(app.buttons["Actions"].firstMatch)
        tap(app.buttons["Merge into one PDF"].firstMatch)
        let merge = app.navigationBars["Merge"].buttons["Merge"]
        XCTAssertTrue(merge.waitForExistence(timeout: patience))
        sleep(1)
        try savePicture("pdf-merge")
        tap(merge)
        let merged = app.buttons.matching(NSPredicate(format: "identifier CONTAINS 'and 1 more'")).firstMatch
        XCTAssertTrue(merged.waitForExistence(timeout: patience))
        tap(app.buttons["Done"].firstMatch)
        tap(merged)
        waitForPage(1, of: 2, in: app)
    }
}
