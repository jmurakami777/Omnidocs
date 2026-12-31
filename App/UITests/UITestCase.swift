import XCTest

/// What the UI tests of all screens have in common.
class UITestCase: XCTestCase {
    let patience: TimeInterval = 60

    override func setUp() {
        continueAfterFailure = false
    }

    /// Shows what stood on the screen when a test failed.
    override func tearDown() {
        guard let run = testRun, run.failureCount + run.unexpectedExceptionCount > 0 else { return }
        let test = name.split(separator: " ").last.map { $0.filter(\.isLetter) } ?? "test"
        MainActor.assumeIsolated {
            try? Self.savePicture("failed-\(test)")
            print("AUDIT: \(test) has failed with \(XCUIApplication().debugDescription)")
        }
    }

    @MainActor
    func launch(_ arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo", "-showsGrid", "NO"] + arguments
        if UIDevice.current.userInterfaceIdiom == .pad { XCUIDevice.shared.orientation = .landscapeLeft }
        app.launch()
        XCTAssertTrue(file("Annex 2.pdf", in: app).waitForExistence(timeout: patience))
        return app
    }

    @MainActor
    func file(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(identifier: name).firstMatch
    }

    /// Waits for an element that is still on its way or not ready yet. A touch beside a sheet would close it.
    @MainActor
    func tap(_ element: XCUIElement) {
        XCTAssertTrue(waitUntil { element.exists }, "\(element) is missing")
        bring(element)
        XCTAssertTrue(waitUntil { element.isHittable && element.isEnabled }, "\(element) cannot be touched")
        element.tap()
    }

    /// On an iPhone, a row of buttons goes on beside the screen.
    @MainActor
    private func bring(_ element: XCUIElement) {
        let app = XCUIApplication()
        for _ in 0..<6 {
            let screen = app.frame, place = element.frame
            guard place.width > 0, place.maxX > screen.maxX || place.maxX < 0 else { return }
            let isRight = place.maxX > screen.maxX, height = place.midY / screen.height
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: isRight ? 0.8 : 0.2, dy: height))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: isRight ? 0.3 : 0.7, dy: height))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    /// For what can be there several times, such as in a menu and under it.
    @MainActor
    func tap(_ name: String, in app: XCUIApplication) {
        let all = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@ OR identifier == %@", name, name))
        var place: XCUIElement?
        let isThere = waitUntil {
            place = all.allElementsBoundByIndex.first { $0.exists && $0.isHittable && $0.isEnabled }
            return place != nil
        }
        XCTAssertTrue(isThere, "\(name) cannot be touched")
        place?.tap()
    }

    @MainActor
    func hasKeyboard(_ element: XCUIElement) -> Bool {
        element.exists && element.value(forKey: "hasKeyboardFocus") as? Bool == true
    }

    /// Waits for the file, because the screen before it can still be moving.
    @MainActor
    func open(_ name: String, in app: XCUIApplication) {
        let button = file(name, in: app)
        XCTAssertTrue(button.waitForExistence(timeout: patience), "\(name) is missing")
        reveal(button, in: app)
        button.tap()
    }

    /// The first touch can come while the list is still moving.
    @MainActor
    func open(_ folder: String, thenOpen name: String, in app: XCUIApplication) {
        open(folder, in: app)
        if !file(name, in: app).waitForExistence(timeout: patience / 3), file(folder, in: app).isHittable {
            open(folder, in: app)
        }
        open(name, in: app)
        // The same can happen here. A file that opens covers the list.
        sleep(3)
        if file(name, in: app).exists, file(name, in: app).isHittable, !app.buttons["Close"].firstMatch.exists {
            print("AUDIT: \(name) needed a second touch")
            open(name, in: app)
        }
    }

    /// The last line on the screen lies under the edge where iOS wants the touches for itself.
    @MainActor
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<4 where element.frame.maxY > app.frame.maxY - 60 { app.swipeUp() }
    }

    /// A list knows only the files that it shows.
    @MainActor
    func isListed(_ name: String, in app: XCUIApplication) -> Bool {
        for _ in 0..<6 {
            if file(name, in: app).waitForExistence(timeout: 2) { return true }
            app.swipeUp()
        }
        return false
    }

    @MainActor
    func chooseMore(_ entry: String, in app: XCUIApplication) {
        tap(app.buttons["More"].firstMatch)
        tap(entry, in: app)
    }

    /// Back to the files, and into the same file again.
    @MainActor
    func reopen(_ name: String, in app: XCUIApplication) {
        tap(app.buttons["Close"].firstMatch)
        XCTAssertTrue(waitUntil { self.file(name, in: app).isHittable }, "The file stayed open")
        open(name, in: app)
    }

    @MainActor
    func chooseFromMenu(_ entry: String, of name: String, in app: XCUIApplication) {
        file(name, in: app).press(forDuration: 1.2)
        let button = app.buttons[entry].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience))
        button.tap()
    }

    @MainActor
    func type(_ text: String, in app: XCUIApplication) {
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.typeText(text)
        app.alerts.buttons["Save"].tap()
    }

    @MainActor
    func enterPassword(_ password: String, in app: XCUIApplication) {
        let field = app.secureTextFields["Password"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        field.tap()
        field.typeText(password)
        app.navigationBars["Password"].buttons["Open"].tap()
    }

    /// Beside the files on an iPad, one step back on an iPhone.
    @MainActor
    func openSidebar(_ app: XCUIApplication) {
        guard !app.descendants(matching: .any)["sidebar.trash"].firstMatch.isHittable else { return }
        app.navigationBars.buttons.firstMatch.tap()
    }

    /// For everything that iOS draws in its own time.
    @MainActor
    func waitUntil(_ isTrue: @MainActor () -> Bool) -> Bool {
        let end = Date.now.addingTimeInterval(patience)
        while Date.now < end {
            if isTrue() { return true }
            sleep(1)
        }
        return false
    }

    /// Whether more than a third of the middle of an element has a strong colour.
    @MainActor
    func isColourful(_ element: XCUIElement) -> Bool {
        let picture = element.screenshot()
        let points = colours(of: picture, in: Self.middle, space: CGColorSpaceCreateDeviceRGB(), bytes: 4)
        return points.filter { ($0.max() ?? 0) - ($0.min() ?? 0) > 40 }.count * 3 > points.count
    }

    static let middle = CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)

    /// The different shades of grey in a part of the screen. Its sides are 1 long.
    @MainActor
    func shades(in part: CGRect = UITestCase.middle) -> Set<[UInt8]> {
        Set(colours(of: XCUIScreen.main.screenshot(), in: part, space: CGColorSpaceCreateDeviceGray(), bytes: 1))
    }

    /// The colours in a part of a picture, reduced to 32 by 32 points.
    @MainActor
    private func colours(
        of picture: XCUIScreenshot, in part: CGRect, space: CGColorSpace, bytes: Int
    ) -> [[UInt8]] {
        guard let image = picture.image.cgImage else { return [] }
        let width = CGFloat(image.width), height = CGFloat(image.height)
        let area = CGRect(
            x: part.minX * width, y: part.minY * height, width: part.width * width, height: part.height * height
        )
        guard let part = image.cropping(to: area) else { return [] }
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
    func savePicture(_ name: String) throws { try Self.savePicture(name) }

    @MainActor
    private static func savePicture(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("screen-\(device)-\(name).png"))
    }
}
