import XCTest

/// Turns files into other formats from the list of files.
final class ConversionUITests: UITestCase {
    @MainActor
    private func convert(_ name: String, to format: String, in app: XCUIApplication) throws {
        XCTAssertTrue(isListed(name, in: app), "\(name) is missing")
        chooseFromMenu("Convert", of: name, in: app)
        XCTAssertTrue(app.navigationBars["Convert"].waitForExistence(timeout: patience))
        let choice = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", format)).firstMatch
        tap(choice)
        sleep(1)
        try savePicture("convert-\(format.lowercased().replacingOccurrences(of: " ", with: "-"))")
        tap(app.buttons["convert.start"].firstMatch)
    }

    @MainActor
    private func waitForFile(_ name: String, in app: XCUIApplication) {
        let ready = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        // For a Word file, iOS first has to start its browser. A busy simulator needs more than a minute for that.
        let isThere = ready.waitForExistence(timeout: patience * 3)
        if !isThere { print("AUDIT: no \(name) in \(app.debugDescription)") }
        XCTAssertTrue(isThere, "\(name) was not made")
    }

    @MainActor
    func testConvertsOfficeFiles() throws {
        let app = launch()
        open("Şertnamalar", in: app)
        XCTAssertTrue(file("Budget.xlsx", in: app).waitForExistence(timeout: patience))
        for name in ["Budget", "Plan", "Report"] {
            let old = name == "Budget" ? "xlsx" : name == "Plan" ? "pptx" : "docx"
            try convert("\(name).\(old)", to: "PDF", in: app)
            waitForFile("\(name).pdf", in: app)
            sleep(2)
        }
        XCTAssertTrue(isListed("Budget.pdf", in: app))
        open("Budget.pdf", in: app)
        sleep(4)
        try savePicture("convert-budget")
    }

    @MainActor
    func testTurnsAWorkbookIntoText() throws {
        let app = launch()
        open("Şertnamalar", in: app)
        try convert("Budget.xlsx", to: "CSV", in: app)
        XCTAssertTrue(
            app.staticTexts["2 new files are ready"].firstMatch.waitForExistence(timeout: patience), "No CSV files"
        )
    }
}
