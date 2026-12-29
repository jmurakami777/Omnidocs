import XCTest

/// What the UI tests of all screens have in common.
class UITestCase: XCTestCase {
    let patience: TimeInterval = 60

    override func setUp() {
        continueAfterFailure = false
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
        let points = middle(of: element.screenshot(), space: CGColorSpaceCreateDeviceRGB(), bytes: 4)
        return points.filter { ($0.max() ?? 0) - ($0.min() ?? 0) > 40 }.count * 3 > points.count
    }

    /// The different shades of grey in the middle of a picture.
    @MainActor
    func shades(of picture: XCUIScreenshot) -> Set<[UInt8]> {
        Set(middle(of: picture, space: CGColorSpaceCreateDeviceGray(), bytes: 1))
    }

    /// The colours in the middle of a picture, reduced to 32 by 32 points.
    @MainActor
    func middle(of picture: XCUIScreenshot, space: CGColorSpace, bytes: Int) -> [[UInt8]] {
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
    func savePicture(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("screen-\(device)-\(name).png"))
    }
}
