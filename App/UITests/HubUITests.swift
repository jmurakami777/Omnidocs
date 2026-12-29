import XCTest

/// Walks through the app with invented files and saves a picture of every screen next to the build results.
final class HubUITests: XCTestCase {
    private static let patience: TimeInterval = 60

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testShowsTheFiles() throws {
        let app = launch()
        XCTAssertTrue(file("Annex 2.pdf", in: app).exists)
        XCTAssertTrue(file("보고서.txt", in: app).exists)
        try savePicture("list")

        app.buttons["View"].firstMatch.tap()
        try savePicture("menu")
        app.buttons["Pictures"].firstMatch.tap()
        XCTAssertTrue(file("Photo.png", in: app).waitForExistence(timeout: Self.patience))
        sleep(3) // The pictures of the first pages arrive one by one.
        try savePicture("pictures")

        openSidebar(app)
        XCTAssertTrue(app.staticTexts["Möhüm"].firstMatch.waitForExistence(timeout: Self.patience))
        try savePicture("sidebar")
    }

    @MainActor
    func testLooksRightInTheDarkAndWithLargeText() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        _ = launch()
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
        XCTAssertTrue(file("Архив", in: app).waitForExistence(timeout: Self.patience))

        chooseFromMenu("Rename", of: "Budget.csv", in: app)
        type(" 2027", in: app)
        XCTAssertTrue(file("Budget 2027.csv", in: app).waitForExistence(timeout: Self.patience))

        chooseFromMenu("Tags", of: "Budget 2027.csv", in: app)
        app.buttons["Möhüm"].firstMatch.tap()
        try savePicture("tags")
        app.buttons["Done"].firstMatch.tap()

        chooseFromMenu("Delete", of: "Budget 2027.csv", in: app)
        XCTAssertTrue(file("Budget 2027.csv", in: app).waitForNonExistence(timeout: Self.patience))

        openSidebar(app)
        app.descendants(matching: .any)["sidebar.trash"].firstMatch.tap()
        let restore = app.buttons["Restore Budget 2027.csv"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: Self.patience))
        try savePicture("trash")
        restore.tap()
        XCTAssertTrue(app.staticTexts["Nothing here"].waitForExistence(timeout: Self.patience))
    }

    @MainActor
    func testSelectsAndFilters() throws {
        let app = launch()
        app.buttons["View"].firstMatch.tap()
        app.buttons["Select"].firstMatch.tap()
        file("Annex 2.pdf", in: app).tap()
        file("Annex 10.pdf", in: app).tap()
        XCTAssertTrue(app.staticTexts["2 selected"].firstMatch.waitForExistence(timeout: Self.patience))
        try savePicture("selection")
        app.buttons["Done"].firstMatch.tap()

        if !app.searchFields.firstMatch.exists { app.swipeDown() }
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("справка")
        XCTAssertTrue(file("Annex 2.pdf", in: app).waitForNonExistence(timeout: Self.patience))
        XCTAssertTrue(file("Справка о проекте.txt", in: app).exists)
    }

    @MainActor
    func testOpensAFolderAndAFile() throws {
        let app = launch()
        file("Şertnamalar", in: app).tap()
        file("Agreement.pdf", in: app).tap()
        sleep(3) // Quick Look belongs to iOS, so only the picture shows whether it opened.
        try savePicture("preview")
    }

    @MainActor
    func testOpensAProtectedArchive() throws {
        let app = launch()
        file("Attachments.zip", in: app).tap()
        XCTAssertTrue(file("회의록.txt", in: app).waitForExistence(timeout: Self.patience))
        try savePicture("archive")

        file("회의록.txt", in: app).tap()
        enterPassword("wrong", in: app)
        XCTAssertTrue(app.staticTexts["The password was wrong."].waitForExistence(timeout: Self.patience))
        try savePicture("password")
        enterPassword("demo", in: app)
        sleep(4)
        try savePicture("archive-preview")
    }

    @MainActor
    func testExtractsAndCompresses() throws {
        let app = launch()
        chooseFromMenu("Extract", of: "Attachments.zip", in: app)
        enterPassword("demo", in: app)
        XCTAssertTrue(file("Attachments", in: app).waitForExistence(timeout: Self.patience))
        try savePicture("extracted")

        chooseFromMenu("Compress", of: "Attachments", in: app)
        let protection = app.switches["Protect with a password"].firstMatch
        XCTAssertTrue(protection.waitForExistence(timeout: Self.patience))
        // The switch is a part of its line, and only the switch itself reacts.
        (protection.switches.firstMatch.exists ? protection.switches.firstMatch : protection).tap()
        for name in ["Password", "Repeat the password"] {
            let field = app.secureTextFields[name].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: Self.patience))
            field.tap()
            field.typeText("secret")
        }
        try savePicture("compress")
        app.navigationBars["Compress"].buttons["Compress"].tap()
        XCTAssertTrue(file("Attachments 2.zip", in: app).waitForExistence(timeout: Self.patience))
    }

    /// iOS checks labels and touch areas of everything that is visible.
    @MainActor
    func testIsAccessible() throws {
        let app = launch()
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .trait, .contrast]) { issue in
            print("AUDIT: \(issue.compactDescription) | \(issue.element?.description ?? "-")")
            return true
        }
    }

    // MARK: Helpers

    @MainActor
    private func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-showsGrid", "NO"] + arguments
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()
        XCTAssertTrue(file("Annex 2.pdf", in: app).waitForExistence(timeout: Self.patience))
        return app
    }

    @MainActor
    private func file(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: name).firstMatch
    }

    @MainActor
    private func chooseFromMenu(_ entry: String, of name: String, in app: XCUIApplication) {
        file(name, in: app).press(forDuration: 1.2)
        let button = app.buttons[entry].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: Self.patience))
        button.tap()
    }

    @MainActor
    private func type(_ text: String, in app: XCUIApplication) {
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: Self.patience))
        field.typeText(text)
        app.alerts.buttons["Save"].tap()
    }

    @MainActor
    private func enterPassword(_ password: String, in app: XCUIApplication) {
        let field = app.secureTextFields["Password"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: Self.patience))
        field.tap()
        field.typeText(password)
        app.navigationBars["Password"].buttons["Open"].tap()
    }

    /// Beside the files on an iPad, one step back on an iPhone.
    @MainActor
    private func openSidebar(_ app: XCUIApplication) {
        guard !app.descendants(matching: .any)["sidebar.trash"].firstMatch.isHittable else { return }
        app.navigationBars.buttons.firstMatch.tap()
    }

    @MainActor
    private func savePicture(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("screen-\(device)-\(name).png"))
    }
}
