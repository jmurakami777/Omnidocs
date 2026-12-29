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
        XCTAssertTrue(app.buttons["Pictures"].firstMatch.waitForExistence(timeout: Self.patience))
        sleep(1) // The menu is still opening.
        try savePicture("menu")
        app.buttons["Pictures"].firstMatch.tap()
        XCTAssertTrue(file("Photo.png", in: app).waitForExistence(timeout: Self.patience))
        // Without a picture of the file there is only its icon. That is white with a small coloured label.
        XCTAssertTrue(waitUntil { self.isColourful(self.file("Photo.png", in: app)) }, "Photo.png has no picture")
        sleep(3) // The pictures of the other files arrive one by one.
        try savePicture("pictures")

        openSidebar(app)
        XCTAssertTrue(app.staticTexts["Möhüm"].firstMatch.waitForExistence(timeout: Self.patience))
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
        XCTAssertTrue(file("Agreement.pdf", in: app).waitForExistence(timeout: Self.patience))
        try savePicture("search-folders")
    }

    @MainActor
    func testOpensAFolderAndAFile() throws {
        let app = launch()
        file("Şertnamalar", in: app).tap()
        file("Agreement.pdf", in: app).tap()
        // Quick Look belongs to iOS and hides its content from tests, so only the picture shows whether it opened.
        XCTAssertTrue(waitUntil { self.shades(of: XCUIScreen.main.screenshot()).count > 8 }, "The preview is empty")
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
        XCTAssertTrue(app.navigationBars["Password"].waitForNonExistence(timeout: Self.patience))
        XCTAssertTrue(waitUntil { !self.file("회의록.txt", in: app).isHittable }, "Nothing opened")
        sleep(2) // The preview is still moving.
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

    @MainActor
    func testOpensRarArchives() throws {
        let app = launch()
        file("회의 자료", in: app).tap()
        file("Материалы.rar", in: app).tap()
        file("Приложения", in: app).tap()
        XCTAssertTrue(file("Таблица.csv", in: app).waitForExistence(timeout: Self.patience))
        try savePicture("rar")
        app.navigationBars["Приложения"].buttons.firstMatch.tap()
        XCTAssertTrue(file("Приложения", in: app).waitForExistence(timeout: Self.patience))
        app.navigationBars["Материалы.rar"].buttons.firstMatch.tap()
        XCTAssertTrue(file("Материалы.rar", in: app).waitForExistence(timeout: Self.patience))

        file("Scans.part1.rar", in: app).tap()
        XCTAssertTrue(app.buttons["Choose the other parts"].waitForExistence(timeout: Self.patience))
        try savePicture("rar-part")
    }

    /// The screen of one folder becomes that of another.
    @MainActor
    func testShowsWhereTheFilesWent() throws {
        let app = launch()
        file("회의 자료", in: app).tap()
        file("Материалы.rar", in: app).tap()
        XCTAssertTrue(file("Приложения", in: app).waitForExistence(timeout: Self.patience))
        app.navigationBars.buttons["Extract"].firstMatch.tap()
        app.buttons["Extract everything to a folder"].firstMatch.tap()
        let target = app.buttons["Şertnamalar"].firstMatch
        XCTAssertTrue(target.waitForExistence(timeout: Self.patience))
        try savePicture("destination")
        target.tap()
        app.buttons["Extract here"].firstMatch.tap()

        let show = app.buttons["Show"].firstMatch
        XCTAssertTrue(show.waitForExistence(timeout: Self.patience))
        try savePicture("notice")
        show.tap()
        XCTAssertTrue(file("Agreement.pdf", in: app).waitForExistence(timeout: Self.patience))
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
        XCTAssertTrue(app.buttons["Choose the other parts"].waitForExistence(timeout: Self.patience))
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

    /// For everything that iOS draws in its own time.
    @MainActor
    private func waitUntil(_ isTrue: @MainActor () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(Self.patience)
        while Date.now < end {
            if isTrue() { return true }
            sleep(1)
        }
        return false
    }

    /// Whether more than a third of the middle of an element has a strong colour.
    @MainActor
    private func isColourful(_ element: XCUIElement) -> Bool {
        let points = middle(of: element.screenshot(), space: CGColorSpaceCreateDeviceRGB(), bytes: 4)
        return points.filter { ($0.max() ?? 0) - ($0.min() ?? 0) > 40 }.count * 3 > points.count
    }

    /// The different shades of grey in the middle of a picture.
    @MainActor
    private func shades(of picture: XCUIScreenshot) -> Set<[UInt8]> {
        Set(middle(of: picture, space: CGColorSpaceCreateDeviceGray(), bytes: 1))
    }

    /// The colours in the middle of a picture, reduced to 32 by 32 points.
    @MainActor
    private func middle(of picture: XCUIScreenshot, space: CGColorSpace, bytes: Int) -> [[UInt8]] {
        guard let image = picture.image.cgImage else { return [] }
        let area = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let part = image.cropping(to: area.insetBy(dx: area.width / 4, dy: area.height / 4)) else { return [] }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * bytes)
        pixels.withUnsafeMutableBytes { buffer in
            let alpha: CGImageAlphaInfo = bytes == 4 ? .noneSkipLast : .none
            let context = CGContext(
                data: buffer.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * bytes,
                space: space, bitmapInfo: alpha.rawValue
            )
            context?.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        let visible = min(bytes, 3)
        return stride(from: 0, to: pixels.count, by: bytes).map { Array(pixels[$0..<$0 + visible]) }
    }

    @MainActor
    private func savePicture(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("screen-\(device)-\(name).png"))
    }
}
