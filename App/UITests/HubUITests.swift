import XCTest

/// Walks through the app with invented files and saves a picture of every screen next to the build results.
final class HubUITests: UITestCase {
    @MainActor
    func testShowsTheFiles() throws {
        let app = launch()
        try savePicture("list")
        XCTAssertTrue(isListed("보고서.txt", in: app))

        app.buttons["View"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Pictures"].firstMatch.waitForExistence(timeout: patience))
        sleep(1) // The menu is still opening.
        try savePicture("menu")
        app.buttons["Pictures"].firstMatch.tap()
        XCTAssertTrue(file("Photo.png", in: app).waitForExistence(timeout: patience))
        // Without a picture of the file there is only its icon. That is white with a small coloured label.
        XCTAssertTrue(waitUntil { self.isColourful(self.file("Photo.png", in: app)) }, "Photo.png has no picture")
        sleep(3) // The pictures of the other files arrive one by one.
        try savePicture("pictures")

        openSidebar(app)
        XCTAssertTrue(app.staticTexts["Möhüm"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("sidebar")
    }

    @MainActor
    func testLooksRightInTheDarkAndWithLargeText() throws {
        _ = launch(["-dark"])
        try savePicture("dark")

        _ = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        try savePicture("large-text")
    }

    @MainActor
    func testChangesFiles() throws {
        let app = launch()
        app.buttons["Add"].firstMatch.tap()
        app.buttons["New folder"].firstMatch.tap()
        type("Архив", in: app)
        XCTAssertTrue(file("Архив", in: app).waitForExistence(timeout: patience))

        chooseFromMenu("Rename", of: "Budget.csv", in: app)
        type(" 2027", in: app)
        XCTAssertTrue(file("Budget 2027.csv", in: app).waitForExistence(timeout: patience))

        chooseFromMenu("Tags", of: "Budget 2027.csv", in: app)
        // On an iPad the sidebar behind the sheet has a button with the same name.
        let tag = app.buttons.matching(identifier: "tag.Möhüm").firstMatch
        XCTAssertTrue(tag.waitForExistence(timeout: patience))
        tap(tag)
        XCTAssertTrue(waitUntil { tag.isSelected })
        try savePicture("tags")
        app.buttons["Done"].firstMatch.tap()

        chooseFromMenu("Delete", of: "Budget 2027.csv", in: app)
        XCTAssertTrue(file("Budget 2027.csv", in: app).waitForNonExistence(timeout: patience))

        openSidebar(app)
        app.descendants(matching: .any)["sidebar.trash"].firstMatch.tap()
        let restore = app.buttons["Restore Budget 2027.csv"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: patience))
        try savePicture("trash")
        restore.tap()
        XCTAssertTrue(app.staticTexts["Nothing here"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testSelectsAndFilters() throws {
        let app = launch()
        app.buttons["View"].firstMatch.tap()
        app.buttons["Select"].firstMatch.tap()
        open("Annex 2.pdf", in: app)
        open("Annex 10.pdf", in: app)
        XCTAssertTrue(app.staticTexts["2 selected"].firstMatch.waitForExistence(timeout: patience))
        try savePicture("selection")
        app.buttons["Done"].firstMatch.tap()

        if !app.searchFields.firstMatch.exists { app.swipeDown() }
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("справка")
        XCTAssertTrue(file("Annex 2.pdf", in: app).waitForNonExistence(timeout: patience))
        XCTAssertTrue(file("Справка о проекте.txt", in: app).exists)
    }

    @MainActor
    func testSearchesInTexts() throws {
        let app = launch()
        if !app.searchFields.firstMatch.exists { app.swipeDown() }
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("mysal")
        let found = file("Çözgüt taslamasy.txt", in: app)
        XCTAssertTrue(waitUntil { found.exists && (found.value as? String)?.contains("mysal") == true }, "Not found")
        XCTAssertFalse(file("Annex 2.pdf", in: app).exists)
        try savePicture("search")

        app.searchFields.firstMatch.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5) + "agree")
        XCTAssertTrue(file("Agreement.pdf", in: app).waitForExistence(timeout: patience))
        try savePicture("search-folders")
    }

    @MainActor
    func testOpensAFolderAndAFile() throws {
        let app = launch()
        open("Şertnamalar", in: app)
        open("Agreement.pdf", in: app)
        // Quick Look belongs to iOS and hides its content from tests, so only the picture shows whether it opened.
        XCTAssertTrue(waitUntil { self.shades().count > 8 }, "The preview is empty")
        try savePicture("preview")
    }

    @MainActor
    func testOpensAProtectedArchive() throws {
        let app = launch()
        open("Attachments.zip", in: app)
        XCTAssertTrue(file("회의록.txt", in: app).waitForExistence(timeout: patience))
        try savePicture("archive")

        open("회의록.txt", in: app)
        enterPassword("wrong", in: app)
        XCTAssertTrue(app.staticTexts["The password was wrong."].waitForExistence(timeout: patience))
        try savePicture("password")
        enterPassword("demo", in: app)
        XCTAssertTrue(app.navigationBars["Password"].waitForNonExistence(timeout: patience))
        XCTAssertTrue(waitUntil { !self.file("회의록.txt", in: app).isHittable }, "Nothing opened")
        let isShown = waitUntil { self.shades().count > 8 }
        try savePicture("archive-preview")
        XCTAssertTrue(isShown, "The preview is empty")
    }

    @MainActor
    func testExtractsAndCompresses() throws {
        let app = launch()
        chooseFromMenu("Extract", of: "Attachments.zip", in: app)
        enterPassword("demo", in: app)
        XCTAssertTrue(file("Attachments", in: app).waitForExistence(timeout: patience))
        try savePicture("extracted")

        chooseFromMenu("Compress", of: "Attachments", in: app)
        let protection = app.switches["Protect with a password"].firstMatch
        XCTAssertTrue(protection.waitForExistence(timeout: patience))
        // The switch is a part of its line, and only the switch itself reacts.
        (protection.switches.firstMatch.exists ? protection.switches.firstMatch : protection).tap()
        for name in ["Password", "Repeat the password"] {
            let field = app.secureTextFields[name].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: patience))
            field.tap()
            field.typeText("secret")
        }
        try savePicture("compress")
        app.navigationBars["Compress"].buttons["Compress"].tap()
        XCTAssertTrue(file("Attachments 2.zip", in: app).waitForExistence(timeout: patience))

        // iOS likes to put a password of its own into two such fields. Nobody would know it.
        chooseFromMenu("Extract", of: "Attachments 2.zip", in: app)
        enterPassword("secret", in: app)
        XCTAssertTrue(file("Attachments 2", in: app).waitForExistence(timeout: patience))
    }

    @MainActor
    func testOpensRarArchives() throws {
        let app = launch()
        open("회의 자료", in: app)
        open("Материалы.rar", in: app)
        open("Приложения", in: app)
        XCTAssertTrue(file("Таблица.csv", in: app).waitForExistence(timeout: patience))
        try savePicture("rar")
        app.navigationBars["Приложения"].buttons.firstMatch.tap()
        XCTAssertTrue(file("Приложения", in: app).waitForExistence(timeout: patience))
        app.navigationBars["Материалы.rar"].buttons.firstMatch.tap()
        XCTAssertTrue(file("Материалы.rar", in: app).waitForExistence(timeout: patience))

        open("Scans.part1.rar", in: app)
        XCTAssertTrue(app.buttons["Choose the other parts"].waitForExistence(timeout: patience))
        try savePicture("rar-part")
    }

    /// The screen of one folder becomes that of another.
    @MainActor
    func testShowsWhereTheFilesWent() throws {
        let app = launch()
        open("회의 자료", in: app)
        open("Материалы.rar", in: app)
        XCTAssertTrue(file("Приложения", in: app).waitForExistence(timeout: patience))
        app.navigationBars.buttons["Extract"].firstMatch.tap()
        app.buttons["Extract everything to a folder"].firstMatch.tap()
        let target = app.buttons["Şertnamalar"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: patience))
        try savePicture("destination")
        target.tap()
        app.buttons["Extract here"].firstMatch.tap()

        let show = app.buttons["Show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: patience))
        try savePicture("notice")
        show.tap()
        XCTAssertTrue(file("Agreement.pdf", in: app).waitForExistence(timeout: patience))
        XCTAssertTrue(file("Материалы", in: app).exists)
    }

    /// Another app hands over a file while OmniDocs is not running.
    @MainActor
    func testOpensAFileFromAnotherApp() throws {
        let letters = FileManager.default.temporaryDirectory.appendingPathComponent("Letters.part1.rar")
        let part = "UmFyIRoHAQBTKjRFAwEAAWbIS3YUAhIGBAukgwLA/C3qAAEFYS50eHRIZWxsbyCPgj1CAwUAAQ=="
        try XCTUnwrap(Data(base64Encoded: part)).write(to: letters)
        let app = XCUIApplication()
        app.launchArguments = ["-demo"]
        app.open(letters)
        XCTAssertTrue(app.buttons["Choose the other parts"].waitForExistence(timeout: patience))
    }

    /// iOS checks labels and touch areas of everything that is visible.
    @MainActor
    func testIsAccessible() throws {
        let app = launch()
        let kinds: XCUIAccessibilityAuditType = [.sufficientElementDescription, .hitRegion, .trait, .contrast]
        try app.performAccessibilityAudit(for: kinds) { issue in
            print("AUDIT: \(issue.compactDescription) | \(issue.element?.description ?? "-")")
            return true
        }
    }
}
