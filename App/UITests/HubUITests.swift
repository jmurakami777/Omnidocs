import XCTest

final class HubUITests: XCTestCase {
    @MainActor
    func testShowsTheStartScreen() throws {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30))
        try saveScreenshot("start")
    }

    /// Goes to the folder of the build results, so that the screens can be looked at after the run.
    @MainActor
    private func saveScreenshot(_ name: String) throws {
        let folder = try XCTUnwrap(ProcessInfo.processInfo.environment["SAMPLE_DIR"])
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        try XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("screen-\(device)-\(name).png"))
    }
}
